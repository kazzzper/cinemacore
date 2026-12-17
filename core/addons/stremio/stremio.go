// Package stremio implements the public Stremio addon protocol: install a
// manifest URL, browse its catalogs, resolve streams. It is deliberately a
// plain library with no gateway route: addon traffic stays on the device, so
// the device's HTTP client (not a signed MovieBox session) does the fetches.
package stremio

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strings"
)

// Manifest is the addon's declared identity and capabilities.
type Manifest struct {
	ID        string       `json:"id"`
	Version   string       `json:"version"`
	Name      string       `json:"name"`
	Resources []string     `json:"resources"`
	Types     []string     `json:"types"`
	Catalogs  []CatalogDef `json:"catalogs"`
	BaseURL   string       `json:"-"`
}

// CatalogDef is one browsable row of an addon.
type CatalogDef struct {
	Type string `json:"type"`
	ID   string `json:"id"`
	Name string `json:"name"`
}

// Meta is one card in a catalog.
type Meta struct {
	ID          string `json:"id"`
	Type        string `json:"type"`
	Name        string `json:"name"`
	Poster      string `json:"poster"`
	ReleaseInfo string `json:"releaseInfo"`
	IMDBRating  string `json:"imdbRating"`
}

// Stream is one playable source.
type Stream struct {
	Name  string `json:"name"`
	Title string `json:"title"`
	URL   string `json:"url"`
	Label string `json:"label,omitempty"`
}

var (
	validManifest = regexp.MustCompile(`^https?://`)
	qualityTag    = regexp.MustCompile(`(?i)\b(2160p|4k|1080p|720p|480p|360p)\b`)
)

// NormalizeManifestURL accepts the URL a user pastes — manifest.json, a bare
// base URL, or a trailing slash — and returns the canonical manifest.json URL.
func NormalizeManifestURL(raw string) (string, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return "", fmt.Errorf("stremio: manifest URL is required")
	}
	if !validManifest.MatchString(raw) {
		return "", fmt.Errorf("stremio: manifest URL must start with http:// or https://")
	}
	if _, err := url.Parse(raw); err != nil {
		return "", fmt.Errorf("stremio: invalid manifest URL: %w", err)
	}
	raw = strings.TrimRight(raw, "/")
	if strings.HasSuffix(strings.ToLower(raw), "/manifest.json") {
		return raw, nil
	}
	return raw + "/manifest.json", nil
}

// ParseManifest decodes a manifest and records the addon's base URL. A manifest
// without an id or name is rejected so a broken addon is skipped cleanly.
func ParseManifest(manifestURL string, data []byte) (Manifest, error) {
	var m Manifest
	if err := json.Unmarshal(data, &m); err != nil {
		return Manifest{}, fmt.Errorf("stremio: decode manifest: %w", err)
	}
	if m.ID == "" && m.Name == "" {
		return Manifest{}, fmt.Errorf("stremio: manifest has no id")
	}
	canonical, err := NormalizeManifestURL(manifestURL)
	if err != nil {
		return Manifest{}, err
	}
	m.BaseURL = strings.TrimSuffix(canonical, "/manifest.json")
	return m, nil
}

// FetchManifest installs an addon by reading its manifest URL.
func FetchManifest(ctx context.Context, hc *http.Client, rawURL string) (Manifest, error) {
	canonical, err := NormalizeManifestURL(rawURL)
	if err != nil {
		return Manifest{}, err
	}
	var data json.RawMessage
	if err := getJSON(ctx, hc, canonical, &data); err != nil {
		return Manifest{}, err
	}
	return ParseManifest(canonical, data)
}

// Supports reports whether the manifest declares a resource (e.g. "catalog").
func (m Manifest) Supports(resource string) bool {
	for _, r := range m.Resources {
		if r == resource {
			return true
		}
	}
	return false
}

// Catalog returns the cards of one catalog row. An addon that fails is
// reported as an error so a caller can skip it instead of failing the screen.
func Catalog(ctx context.Context, hc *http.Client, m Manifest, contentType, catalogID string) ([]Meta, error) {
	if m.BaseURL == "" {
		return nil, fmt.Errorf("stremio: manifest has no base URL")
	}
	u := fmt.Sprintf("%s/catalog/%s/%s.json", m.BaseURL, url.PathEscape(contentType), url.PathEscape(catalogID))
	var out struct {
		Metas []Meta `json:"metas"`
	}
	if err := getJSON(ctx, hc, u, &out); err != nil {
		return nil, err
	}
	metas := make([]Meta, 0, len(out.Metas))
	for _, meta := range out.Metas {
		if meta.ID == "" || meta.Name == "" {
			continue
		}
		if meta.Type == "" {
			meta.Type = contentType
		}
		metas = append(metas, meta)
	}
	return metas, nil
}

// Streams resolves labelled playable streams for one meta id. Entries without
// an HTTP url (e.g. torrent infoHashes) are dropped because the existing
// player cannot open them.
func Streams(ctx context.Context, hc *http.Client, m Manifest, contentType, id string) ([]Stream, error) {
	if m.BaseURL == "" {
		return nil, fmt.Errorf("stremio: manifest has no base URL")
	}
	u := fmt.Sprintf("%s/stream/%s/%s.json", m.BaseURL, url.PathEscape(contentType), url.PathEscape(id))
	var out struct {
		Streams []Stream `json:"streams"`
	}
	if err := getJSON(ctx, hc, u, &out); err != nil {
		return nil, err
	}
	streams := make([]Stream, 0, len(out.Streams))
	for _, st := range out.Streams {
		if !validManifest.MatchString(st.URL) {
			continue
		}
		st.Label = QualityLabel(st.Title, st.Name)
		streams = append(streams, st)
	}
	return streams, nil
}

// QualityLabel extracts a resolution label from the stream title/name, or
// falls back to the addon's own name.
func QualityLabel(title, name string) string {
	if tag := qualityTag.FindString(title); tag != "" {
		return strings.ToUpper(tag)
	}
	if tag := qualityTag.FindString(name); tag != "" {
		return strings.ToUpper(tag)
	}
	if strings.TrimSpace(name) != "" {
		return strings.TrimSpace(name)
	}
	return "Stream"
}

func getJSON(ctx context.Context, hc *http.Client, u string, out any) error {
	if hc == nil {
		hc = http.DefaultClient
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return fmt.Errorf("stremio: build request: %w", err)
	}
	req.Header.Set("Accept", "application/json")
	resp, err := hc.Do(req)
	if err != nil {
		return fmt.Errorf("stremio: get %s: %w", u, err)
	}
	defer resp.Body.Close()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("stremio: get %s -> %d", u, resp.StatusCode)
	}
	if err := json.NewDecoder(resp.Body).Decode(out); err != nil {
		return fmt.Errorf("stremio: decode %s: %w", u, err)
	}
	return nil
}
