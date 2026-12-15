package livetv

import (
	"context"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/session"
)

func fixture(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "contracts", "fixtures", name))
	if err != nil {
		t.Fatalf("read fixture %s: %v", name, err)
	}
	return b
}

func clientFor(t *testing.T, routes map[string][]byte) *Client {
	t.Helper()
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for suffix, body := range routes {
			if strings.HasSuffix(r.URL.Path, suffix) {
				_, _ = w.Write(body)
				return
			}
		}
		http.NotFound(w, r)
	}))
	t.Cleanup(srv.Close)
	return New(session.New(session.Config{Hosts: []string{srv.URL}}))
}

func TestCountriesFromSharedFixture(t *testing.T) {
	c := clientFor(t, map[string][]byte{"/tv-country-list": fixture(t, "tv-country-list.json")})
	items, err := c.Countries(context.Background())
	if err != nil {
		t.Fatalf("Countries: %v", err)
	}
	if len(items) != 151 {
		t.Fatalf("countries = %d, want 151 (live capture 2026-12-15)", len(items))
	}
	if items[0].Code == "" || items[0].Name == "" {
		t.Fatalf("first country not mapped: %+v", items[0])
	}
}

func TestChannelsPageAndEmptyRegion(t *testing.T) {
	c := clientFor(t, map[string][]byte{
		"/tv-channel-list-by-country": fixture(t, "tv-channel-list-US.json"),
	})
	page, err := c.Channels(context.Background(), "us", 1)
	if err != nil {
		t.Fatalf("Channels: %v", err)
	}
	if len(page.Items) != 10 || !page.HasMore || page.Total == 0 {
		t.Fatalf("US page = items %d hasMore %v total %d", len(page.Items), page.HasMore, page.Total)
	}
	hls, alt := PrimaryHLS(page.Items[0])
	if hls == "" || !strings.Contains(hls, ".m3u8") {
		t.Fatalf("primary HLS = %q (alternates %v)", hls, alt)
	}

	empty := clientFor(t, map[string][]byte{
		"/tv-channel-list-by-country": fixture(t, "tv-channel-list-GB-empty.json"),
	})
	gb, err := empty.Channels(context.Background(), "GB", 1)
	if err != nil {
		t.Fatalf("GB Channels returned error for empty region: %v", err)
	}
	if len(gb.Items) != 0 || gb.HasMore {
		t.Fatalf("GB page = %+v, want empty designed state", gb)
	}
}

func TestPrimaryHLSPicksFirstHLSAndKeepsAlternates(t *testing.T) {
	primary, alt := PrimaryHLS(models.LiveChannel{Streams: []models.LiveStream{
		{URL: "https://cdn.invalid/a.flv", Type: "flv"},
		{URL: "https://cdn.invalid/b.m3u8", Type: "hls"},
		{URL: "https://cdn.invalid/c.m3u8", Type: "hls"},
	}})
	if primary != "https://cdn.invalid/b.m3u8" || len(alt) != 1 || alt[0] != "https://cdn.invalid/c.m3u8" {
		t.Fatalf("primary=%q alt=%v", primary, alt)
	}
}
