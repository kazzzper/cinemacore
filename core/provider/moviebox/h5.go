package moviebox

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/solo12345689/cinemacore/core/models"
)

// h5DomainPool is the production H5 web BFF domain pool in failover order.
// h5-api.aoneroom.com is the live edge the movieboxhd.net site uses; the
// mirror domains keep the rung alive when it is down. 123moviesfree.club now
// answers 404 for detail lookups, so it stays last.
var h5DomainPool = []string{
	"https://h5-api.aoneroom.com",
	"https://movieboxhd.net",
	"https://movie-box.co",
	"https://movieboxonline.net",
	"https://netnaija.film",
	"https://123moviesfree.club",
}

// h5Referer is the referer/origin pair the live H5 edge expects; other
// referers answer 404 on detail and play.
const h5Referer = "https://movieboxhd.net"

// h5UserAgent mirrors the mobile browser the H5 site serves.
const h5UserAgent = "Mozilla/5.0 (Linux; Android 15; Pixel 9) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Mobile Safari/537.36"

// h5FetcURL and h5FetchThief are the byte-exact identity headers the H5
// gateway checks: the value is the literal text followed by one raw 0xA0 byte
// (not UTF-8 C2 A0), so they are stored as strings holding that single byte
// and never round-tripped through a text encoder.
const (
	h5FetcURL    = "h5sec\xa0"
	h5FetchThief = "everyday\xa0"
)

// h5Client is shared across lookups; responses are small JSON documents.
var h5Client = &http.Client{Timeout: 12 * time.Second}

// h5Get performs one raw H5 GET with the identity headers. Returns the status
// and body; transport failures surface as status 0.
func h5Get(ctx context.Context, rawURL, referer string) (int, []byte) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, rawURL, nil)
	if err != nil {
		return 0, nil
	}
	req.Header.Set("User-Agent", h5UserAgent)
	req.Header.Set("Accept", "application/json")
	req.Header.Set("Accept-Encoding", "identity")
	req.Header.Set("Connection", "close")
	req.Header.Set("Referer", referer)
	req.Header.Set("Origin", h5Referer)
	req.Header.Set("X-Client-Info", `{"timezone":"Asia/Kolkata"}`)
	req.Header.Set("X-Request-Lang", "en")
	// Setting the map directly preserves the raw 0xA0 byte in the value
	// (the H5 contract); the canonical Set path would re-encode it.
	req.Header["x-fetc-url"] = []string{h5FetcURL}
	req.Header["x-fetch-thief"] = []string{h5FetchThief}
	resp, err := h5Client.Do(req)
	if err != nil {
		return 0, nil
	}
	defer resp.Body.Close()
	body, err := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
	if err != nil {
		return resp.StatusCode, nil
	}
	return resp.StatusCode, body
}

// h5DetailPath resolves the title's web detail slug from the H5 BFF, required
// by the play endpoint. Empty means no domain knows the title.
func (p *Provider) h5DetailPath(ctx context.Context, id string) string {
	rawID := url.QueryEscape(id)
	for _, domain := range p.h5 {
		if ctx.Err() != nil {
			return ""
		}
		rawURL := fmt.Sprintf("%s/wefeed-h5api-bff/detail?subjectId=%s", domain, rawID)
		status, body := h5Get(ctx, rawURL, h5Referer+"/")
		if status != http.StatusOK {
			continue
		}
		var doc struct {
			Data struct {
				Subject struct {
					DetailPath string `json:"detailPath"`
				} `json:"subject"`
			} `json:"data"`
		}
		if json.Unmarshal(body, &doc) == nil && doc.Data.Subject.DetailPath != "" {
			return doc.Data.Subject.DetailPath
		}
	}
	return ""
}

// h5Stream is the H5 web play rung: the same signed MP4s the site plays,
// served when every native rung has only a decoy. It needs the title's detail
// slug, looked up once per call.
func (p *Provider) h5Stream(ctx context.Context, id string, season, episode int) (models.Stream, bool) {
	detailPath := p.h5DetailPath(ctx, id)
	if detailPath == "" {
		return models.Stream{}, false
	}
	se := max(season, 0)
	ep := max(episode, 0)
	var out models.Stream
	seen := map[string]struct{}{}
	for _, domain := range p.h5 {
		if ctx.Err() != nil {
			return models.Stream{}, false
		}
		rawURL := fmt.Sprintf(
			"%s/wefeed-h5api-bff/subject/play?subjectId=%s&se=%d&ep=%d&detailPath=%s&streamSignType=1",
			domain, url.QueryEscape(id), se, ep, url.QueryEscape(detailPath),
		)
		status, body := h5Get(ctx, rawURL, h5Referer+"/detail/"+detailPath)
		if status != http.StatusOK {
			continue
		}
		// The H5 response is the same {code,message,data} envelope as the
		// mobile BFF; h5Get does not unwrap it the way the signed session's
		// call does, so decode the payload container by hand.
		var envelope struct {
			Data wirePlayInfo `json:"data"`
		}
		if json.Unmarshal(body, &envelope) != nil {
			continue
		}
		info := envelope.Data
		for _, s := range info.Streams {
			if s.Duration > 0 && s.Duration < 90 {
				continue // notice-length clip
			}
			target := s.URL
			if manifest, ok := manifestFromSignCookie(s.SignCookie); ok {
				target = manifest
			}
			if !usableURL(target) {
				continue
			}
			if out.URL == "" {
				out.URL = target
				out.Headers = streamHeaders(s.SignCookie)
			}
			labels := splitList(s.Resolutions)
			if len(labels) == 0 {
				labels = []string{"Auto"}
			}
			for _, label := range labels {
				key := label + "\x00" + target
				if _, dup := seen[key]; dup {
					continue
				}
				seen[key] = struct{}{}
				out.Qualities = append(out.Qualities, models.Quality{
					Label: h5QualityLabel(label), URL: target, Size: s.Size, Cookie: s.SignCookie,
				})
			}
		}
		if len(out.Qualities) > 0 {
			sortQualityDesc(out.Qualities)
			return out, true
		}
	}
	return models.Stream{}, false
}

// h5QualityLabel normalizes `1080` to `1080p`, matching the mobile clients.
func h5QualityLabel(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return "Auto"
	}
	numeric := true
	for _, r := range trimmed {
		if r < '0' || r > '9' {
			numeric = false
			break
		}
	}
	if numeric {
		return trimmed + "p"
	}
	return trimmed
}
