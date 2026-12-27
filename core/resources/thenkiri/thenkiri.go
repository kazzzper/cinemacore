// Package thenkiri is a resource detector over Thenkiri's WordPress posts. It
// returns the DownloadWella gate URLs the posts link to; it never follows the
// gate or the direct file, because both depend on the requesting device.
package thenkiri

import (
	"context"
	"encoding/json"
	"fmt"
	"html"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/resources"
)

// ID is the detector's stable name in responses and logs.
const ID = "thenkiri"

// EnabledIn reports whether CINEMACORE_RESOURCES includes the Thenkiri token.
func EnabledIn(list string) bool {
	for _, part := range strings.Split(list, ",") {
		if strings.TrimSpace(part) == ID {
			return true
		}
	}
	return false
}

const (
	defaultBase  = "https://thenkiri.com"
	maxPosts     = 10
	maxResults   = 20
	maxInFlight  = 2
	pageLimit    = 300_000
	cacheTTL     = 10 * time.Minute
	cacheMax     = 64
	retryBackoff = time.Second
)

// Detector reads Thenkiri search results and post pages.
type Detector struct {
	client    *http.Client
	base      string
	now       func() time.Time
	retryWait time.Duration

	// sem bounds concurrent upstream calls so one search cannot fan out into
	// every matching post at once.
	sem chan struct{}

	mu    sync.Mutex
	cache map[string]cacheEntry
}

type cacheEntry struct {
	items   []models.ResourceDetector
	expires time.Time
}

// New returns a Thenkiri detector with the given HTTP client.
func New(client *http.Client) *Detector {
	if client == nil {
		client = &http.Client{Timeout: 3 * time.Second}
	}
	return &Detector{
		client:    client,
		base:      defaultBase,
		now:       time.Now,
		retryWait: retryBackoff,
		sem:       make(chan struct{}, maxInFlight),
		cache:     map[string]cacheEntry{},
	}
}

// ID returns the detector name.
func (d *Detector) ID() string { return ID }

// Find searches Thenkiri for the requested title and returns the gate links in
// the matching posts. It returns a slice (possibly empty), never nil on success.
func (d *Detector) Find(ctx context.Context, req resources.Request) ([]models.ResourceDetector, error) {
	title := strings.TrimSpace(req.Title)
	if title == "" {
		return []models.ResourceDetector{}, nil
	}
	key := cacheKey(req)
	if items, ok := d.cached(key); ok {
		return items, nil
	}
	var posts []wpPost
	var err error
	if req.Season > 0 {
		posts, err = d.search(ctx, fmt.Sprintf("%s Season %d", title, req.Season))
		if err != nil {
			return nil, err
		}
		if len(posts) == 0 {
			posts, err = d.search(ctx, title)
		}
	} else {
		posts, err = d.search(ctx, title)
	}
	if err != nil {
		return nil, err
	}
	out := make([]models.ResourceDetector, 0)
	seen := map[string]struct{}{}
	postChecked := 0
	postFailures := 0
	var firstPostErr error
	for _, post := range posts {
		if len(out) >= maxResults {
			break
		}
		name, year := splitPostTitle(post.Title.Rendered)
		if !titleMatches(name, title) {
			continue
		}
		if req.Season == 0 && req.Episode == 0 && req.Year != 0 && year != 0 && req.Year != year {
			continue
		}
		postChecked++
		page, err := d.get(ctx, post.Link)
		if err != nil {
			postFailures++
			if firstPostErr == nil {
				firstPostErr = err
			}
			continue
		}
		for _, gate := range gateLinks(page) {
			if len(out) >= maxResults {
				break
			}
			item, ok := toResource(gate, req)
			if !ok {
				continue
			}
			if _, dup := seen[item.ResourceID]; dup {
				continue
			}
			seen[item.ResourceID] = struct{}{}
			out = append(out, item)
		}
	}
	if len(out) == 0 && postFailures > 0 {
		if postFailures == postChecked && firstPostErr != nil {
			return nil, firstPostErr
		}
		// Partial failure: return empty without poisoning the cache.
		return out, nil
	}
	d.store(key, out)
	return out, nil
}

type wpPost struct {
	ID    int    `json:"id"`
	Link  string `json:"link"`
	Title struct {
		Rendered string `json:"rendered"`
	} `json:"title"`
}

func (d *Detector) search(ctx context.Context, title string) ([]wpPost, error) {
	q := url.Values{}
	q.Set("search", title)
	q.Set("per_page", strconv.Itoa(maxPosts))
	q.Set("_fields", "id,link,title,date")
	raw, err := d.get(ctx, d.base+"/wp-json/wp/v2/posts?"+q.Encode())
	if err != nil {
		return nil, err
	}
	var posts []wpPost
	if err := json.Unmarshal([]byte(raw), &posts); err != nil {
		return nil, fmt.Errorf("thenkiri: decode search: %w", err)
	}
	return posts, nil
}

func (d *Detector) get(ctx context.Context, target string) (string, error) {
	select {
	case d.sem <- struct{}{}:
		defer func() { <-d.sem }()
	case <-ctx.Done():
		return "", ctx.Err()
	}
	for attempt := 0; ; attempt++ {
		r, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
		if err != nil {
			return "", err
		}
		r.Header.Set("User-Agent", "Mozilla/5.0")
		resp, err := d.client.Do(r)
		if err != nil {
			return "", fmt.Errorf("thenkiri: get %s: %w", target, err)
		}
		b, readErr := io.ReadAll(io.LimitReader(resp.Body, pageLimit))
		resp.Body.Close()
		if readErr != nil {
			return "", fmt.Errorf("thenkiri: read %s: %w", target, readErr)
		}
		// One bounded retry after a rate limit or a refusal; the host is small
		// and a tight retry loop would only extend the block.
		if (resp.StatusCode == http.StatusTooManyRequests || resp.StatusCode == http.StatusForbidden) && attempt == 0 {
			if d.retryWait > 0 {
				timer := time.NewTimer(d.retryWait)
				select {
				case <-timer.C:
				case <-ctx.Done():
					timer.Stop()
					return "", ctx.Err()
				}
			}
			continue
		}
		if resp.StatusCode != http.StatusOK {
			return "", fmt.Errorf("thenkiri: get %s: status %d", target, resp.StatusCode)
		}
		return string(b), nil
	}
}

var (
	anchorRe     = regexp.MustCompile(`(?is)<a\b[^>]*\bhref\s*=\s*"([^"]+)"`)
	titleYear    = regexp.MustCompile(`\((\d{4})\)`)
	qualityRe    = regexp.MustCompile(`(?i)\b(2160p|1080p|720p|480p|360p)\b`)
	episodeRe    = regexp.MustCompile(`(?i)(?:^|[^a-z0-9])s(\d{1,2})[ ._-]?e(\d{1,3})(?:[^0-9]|$)`)
	nonAlnumRe   = regexp.MustCompile(`[^a-z0-9 ]+`)
	spaceRe      = regexp.MustCompile(`\s+`)
	titleNoiseRe = regexp.MustCompile(`(?i)\b(?:season\s+\d+(?:\s*[-–]\s*\d+)?|s\d{1,2}(?:\s*e\d{1,3})?|episode\s+\d+|ep\s*\d+|complete(?:\s+series|\s+season)?|full\s+movie|series|movie|hindi\s+dubbed|dual\s+audio|web\s*-?rip|web\s*-?dl|blu\s*-?ray|hdrip|hdcam)\b.*$`)
)

// titleMatches reports whether a WordPress post title matches the requested
// title after ignoring trailing season/episode/release descriptors.
func titleMatches(postName, reqTitle string) bool {
	p := normalize(postName)
	q := normalize(reqTitle)
	if p == "" || q == "" {
		return true
	}
	if p == q {
		return true
	}
	pClean := strings.TrimSpace(titleNoiseRe.ReplaceAllString(p, ""))
	qClean := strings.TrimSpace(titleNoiseRe.ReplaceAllString(q, ""))
	return pClean == qClean
}

// splitPostTitle reads "Name (2026) | Download ..." into a clean name and year.
func splitPostTitle(rendered string) (string, int) {
	t := html.UnescapeString(rendered)
	if i := strings.Index(t, "|"); i >= 0 {
		t = t[:i]
	}
	t = strings.TrimSpace(t)
	year := 0
	if m := titleYear.FindStringSubmatch(t); m != nil {
		year, _ = strconv.Atoi(m[1])
		t = strings.TrimSpace(titleYear.ReplaceAllString(t, ""))
	}
	return t, year
}

func normalize(s string) string {
	s = strings.ToLower(s)
	s = nonAlnumRe.ReplaceAllString(s, " ")
	return strings.TrimSpace(spaceRe.ReplaceAllString(s, " "))
}

// gateLinks returns unique DownloadWella gate URLs in an HTML page.
func gateLinks(page string) []string {
	seen := map[string]struct{}{}
	out := make([]string, 0)
	for _, m := range anchorRe.FindAllStringSubmatch(page, -1) {
		raw := strings.TrimSpace(html.UnescapeString(m[1]))
		u, err := url.Parse(raw)
		if err != nil {
			continue
		}
		host := strings.ToLower(u.Hostname())
		if host != "downloadwella.com" && !strings.HasSuffix(host, ".downloadwella.com") {
			continue
		}
		if !strings.HasSuffix(strings.ToLower(u.Path), ".html") {
			continue
		}
		u.Fragment = ""
		u.RawQuery = ""
		clean := u.String()
		if _, dup := seen[clean]; dup {
			continue
		}
		seen[clean] = struct{}{}
		out = append(out, clean)
	}
	return out
}

func toResource(gate string, req resources.Request) (models.ResourceDetector, bool) {
	u, err := url.Parse(gate)
	if err != nil {
		return models.ResourceDetector{}, false
	}
	file := u.Path[strings.LastIndex(u.Path, "/")+1:]
	file = strings.TrimSuffix(file, ".html")
	if file == "" {
		return models.ResourceDetector{}, false
	}
	season, episode, hasEp := sessionEpisode(file)
	if req.Season > 0 && (!hasEp || season != req.Season) {
		return models.ResourceDetector{}, false
	}
	if req.Episode > 0 && (!hasEp || episode != req.Episode) {
		return models.ResourceDetector{}, false
	}
	quality := ""
	if m := qualityRe.FindStringSubmatch(file); m != nil {
		quality = strings.ToLower(m[1])
	}
	item := models.ResourceDetector{
		ResourceID: ID + ":" + strings.TrimPrefix(u.Path, "/"),
		Name:       file,
		Provider:   ID,
		Kind:       models.KindDownload,
		URL:        gate,
		Quality:    quality,
		Season:     season,
		Episode:    episode,
	}
	return item, true
}

// sessionEpisode reads SxxEyy from a file name.
func sessionEpisode(file string) (int, int, bool) {
	m := episodeRe.FindStringSubmatch(file)
	if m == nil {
		return 0, 0, false
	}
	s, _ := strconv.Atoi(m[1])
	e, _ := strconv.Atoi(m[2])
	return s, e, true
}

func cacheKey(req resources.Request) string {
	return fmt.Sprintf("%s|%d|%d|%d|%s", normalize(req.Title), req.Year, req.Season, req.Episode, req.Kind)
}

func (d *Detector) cached(key string) ([]models.ResourceDetector, bool) {
	d.mu.Lock()
	defer d.mu.Unlock()
	e, ok := d.cache[key]
	if !ok || d.now().After(e.expires) {
		if ok {
			delete(d.cache, key)
		}
		return nil, false
	}
	return append([]models.ResourceDetector{}, e.items...), true
}

func (d *Detector) store(key string, items []models.ResourceDetector) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if len(d.cache) >= cacheMax {
		for k := range d.cache {
			delete(d.cache, k)
			break
		}
	}
	d.cache[key] = cacheEntry{items: append([]models.ResourceDetector{}, items...), expires: d.now().Add(cacheTTL)}
}
