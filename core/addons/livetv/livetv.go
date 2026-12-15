// Package livetv is Add-on B: a country/channel browser that resolves plain
// HLS URLs. It uses the signed session only to read the MovieBox listing; the
// stream URLs it returns are played with no MovieBox headers, because the HLS
// hosts are third-party CDNs (verified live 2026-12-12).
package livetv

import (
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"strings"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/session"
)

// Flag is the CINEMACORE_ADDONS token that enables the Live TV routes.
const Flag = "live-tv"

// MaxPage bounds channel paging so a broken pager cannot loop.
const MaxPage = 200

// Enabled reports whether the add-on token is listed in CINEMACORE_ADDONS.
func Enabled() bool { return EnabledIn(os.Getenv("CINEMACORE_ADDONS")) }

// EnabledIn is Enabled for an explicit list.
func EnabledIn(list string) bool {
	for _, part := range strings.Split(list, ",") {
		if strings.TrimSpace(part) == Flag {
			return true
		}
	}
	return false
}

// Client reads the live catalogue through a signed session.
type Client struct{ s *session.Client }

// New returns a Live TV client.
func New(s *session.Client) *Client { return &Client{s: s} }

// Countries returns every country the provider publishes.
func (c *Client) Countries(ctx context.Context) ([]models.LiveCountry, error) {
	var env envelope
	if err := c.get(ctx, "/wefeed-mobile-bff/live/tv-country-list", "", &env); err != nil {
		return nil, err
	}
	var data struct {
		Items []struct {
			Code string `json:"countryCode"`
			Name string `json:"countryName"`
			Flag string `json:"countryFlag"`
		} `json:"items"`
	}
	if err := json.Unmarshal(env.Data, &data); err != nil {
		return nil, fmt.Errorf("livetv: decode countries: %w", err)
	}
	out := make([]models.LiveCountry, 0, len(data.Items))
	for _, it := range data.Items {
		if it.Code == "" {
			continue
		}
		out = append(out, models.LiveCountry{Code: strings.ToUpper(it.Code), Name: it.Name, Flag: it.Flag})
	}
	return out, nil
}

// Channels returns one page of channels for a country. An empty list is a
// designed answer ("not available in this region"), not an error.
func (c *Client) Channels(ctx context.Context, country string, page int) (models.LiveChannelPage, error) {
	country = strings.ToUpper(strings.TrimSpace(country))
	if page < 1 {
		page = 1
	}
	if page > MaxPage {
		page = MaxPage
	}
	var env envelope
	path := "/wefeed-mobile-bff/live/tv-channel-list-by-country?countryCode=" + country + "&page=" + strconv.Itoa(page)
	if err := c.get(ctx, path, "", &env); err != nil {
		return models.LiveChannelPage{}, err
	}
	var data wirePage
	if err := json.Unmarshal(env.Data, &data); err != nil {
		return models.LiveChannelPage{}, fmt.Errorf("livetv: decode channels: %w", err)
	}
	return data.page(page), nil
}

// Channel resolves one channel detail.
func (c *Client) Channel(ctx context.Context, id string) (models.LiveChannel, error) {
	id = strings.TrimSpace(id)
	if id == "" {
		return models.LiveChannel{}, fmt.Errorf("livetv: missing channel id")
	}
	var env envelope
	if err := c.get(ctx, "/wefeed-mobile-bff/live/tv-channel?channelId="+id, "", &env); err != nil {
		return models.LiveChannel{}, err
	}
	var wire wireChannel
	if err := json.Unmarshal(env.Data, &wire); err != nil {
		return models.LiveChannel{}, fmt.Errorf("livetv: decode channel: %w", err)
	}
	return wire.channel(), nil
}

// LogChannel logs the channel id, never its stream URL: the CDN URL is a
// bearer-like token in some providers' setups.
func LogChannel(log *slog.Logger, ch models.LiveChannel) {
	if log == nil {
		return
	}
	log.Info("livetv channel", "id", ch.ID, "streams", len(ch.Streams))
}

type envelope struct {
	Code    int             `json:"code"`
	Message string          `json:"message"`
	Data    json.RawMessage `json:"data"`
}

func (c *Client) get(ctx context.Context, path, body string, env *envelope) error {
	if c == nil || c.s == nil {
		return fmt.Errorf("livetv: no session")
	}
	raw, err := c.s.Do(ctx, http.MethodGet, path, body)
	if err != nil {
		return err
	}
	if err := json.Unmarshal(raw, env); err != nil {
		return fmt.Errorf("livetv: decode envelope: %w", err)
	}
	if env.Code != 0 {
		return fmt.Errorf("livetv: upstream code %d: %s", env.Code, env.Message)
	}
	return nil
}

// flexInt accepts the pager's mixed encoding: some builds send strings, some
// numbers, and both reached the same route.
type flexInt int

func (f *flexInt) UnmarshalJSON(b []byte) error {
	s := strings.Trim(string(b), `"`)
	if s == "" || s == "null" {
		*f = 0
		return nil
	}
	n, err := strconv.Atoi(s)
	if err != nil {
		return err
	}
	*f = flexInt(n)
	return nil
}

type wirePager struct {
	Page       flexInt `json:"page"`
	TotalCount flexInt `json:"totalCount"`
	HasMore    bool    `json:"hasMore"`
}

type wirePage struct {
	Pager wirePager     `json:"pager"`
	Items []wireChannel `json:"items"`
}

func (p wirePage) page(requested int) models.LiveChannelPage {
	out := models.LiveChannelPage{Page: requested, HasMore: p.Pager.HasMore, Total: int(p.Pager.TotalCount)}
	for _, it := range p.Items {
		out.Items = append(out.Items, it.channel())
	}
	if out.Items == nil {
		out.Items = []models.LiveChannel{}
	}
	return out
}

type wireStream struct {
	URL     string `json:"url"`
	URLType string `json:"urlType"`
	Name    string `json:"name"`
}

type wireChannel struct {
	ID      string `json:"channelId"`
	Title   string `json:"title"`
	Country string `json:"countryCode"`
	Logo    struct {
		URL string `json:"url"`
	} `json:"countryFlagImage"`
	Image struct {
		URL string `json:"url"`
	} `json:"image"`
	Streams []wireStream `json:"streams"`
}

func (w wireChannel) channel() models.LiveChannel {
	ch := models.LiveChannel{
		ID:      w.ID,
		Title:   strings.TrimSpace(w.Title),
		Country: strings.ToUpper(w.Country),
		Logo:    first(w.Image.URL, w.Logo.URL),
	}
	for _, st := range w.Streams {
		if st.URL == "" {
			continue
		}
		ch.Streams = append(ch.Streams, models.LiveStream{
			URL: st.URL, Type: strings.ToLower(st.URLType), Name: st.Name,
		})
	}
	return ch
}

// PrimaryHLS returns the first HLS stream and the remaining ones as alternates.
func PrimaryHLS(ch models.LiveChannel) (string, []string) {
	primary := ""
	var alt []string
	for _, st := range ch.Streams {
		isHLS := st.Type == "hls" || strings.Contains(strings.ToLower(st.URL), ".m3u8")
		if !isHLS || st.URL == "" {
			continue
		}
		if primary == "" {
			primary = st.URL
			continue
		}
		alt = append(alt, st.URL)
	}
	return primary, alt
}

func first(vals ...string) string {
	for _, v := range vals {
		if v != "" {
			return v
		}
	}
	return ""
}
