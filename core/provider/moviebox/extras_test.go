package moviebox

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/solo12345689/cinemacore/core/session"
)

func fixtureBytes(t *testing.T, name string) []byte {
	t.Helper()
	b, err := os.ReadFile(filepath.Join("..", "..", "..", "contracts", "fixtures", name))
	if err != nil {
		t.Fatalf("read fixture %s: %v", name, err)
	}
	return b
}

func fixtureServer(t *testing.T, routes map[string][]byte) *httptest.Server {
	t.Helper()
	return httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		for suffix, body := range routes {
			if strings.HasSuffix(r.URL.Path, suffix) {
				_, _ = w.Write(body)
				return
			}
		}
		http.NotFound(w, r)
	}))
}

func TestDiscoveryMapsSharedFixture(t *testing.T) {
	body := fixtureBytes(t, "discovery.json")
	srv := fixtureServer(t, map[string][]byte{"/daily-movie-rec": body})
	defer srv.Close()

	items, err := newProvider(t, srv).Discovery(context.Background())
	if err != nil {
		t.Fatalf("Discovery: %v", err)
	}
	var env struct {
		Data struct {
			Items []json.RawMessage `json:"items"`
		} `json:"data"`
	}
	if err := json.Unmarshal(body, &env); err != nil {
		t.Fatalf("fixture: %v", err)
	}
	if len(items) != len(env.Data.Items) || len(items) == 0 {
		t.Fatalf("items = %d, want %d from fixture", len(items), len(env.Data.Items))
	}
	if items[0].ID == "" || items[0].Title == "" {
		t.Fatalf("first item not mapped: %+v", items[0])
	}
}

func TestSearchSubtitlesMapsSharedFixture(t *testing.T) {
	body := fixtureBytes(t, "subtitle-search.json")
	srv := fixtureServer(t, map[string][]byte{"/subtitle-search": body})
	defer srv.Close()

	hits, err := newProvider(t, srv).SearchSubtitles(context.Background(), "avatar")
	if err != nil {
		t.Fatalf("SearchSubtitles: %v", err)
	}
	if len(hits) != 2 {
		t.Fatalf("hits = %d, want 2 (%+v)", len(hits), hits)
	}
	if hits[0].Lang != "en" || hits[0].Name != "English" || !strings.HasSuffix(hits[0].URL, ".vtt") {
		t.Fatalf("first hit not mapped: %+v", hits[0])
	}
	empty, err := newProvider(t, srv).SearchSubtitles(context.Background(), "  ")
	if err != nil || len(empty) != 0 {
		t.Fatalf("blank query = %+v, %v; want empty nil error", empty, err)
	}
}

func TestFiltersParsesSharedSchemaFixture(t *testing.T) {
	body := fixtureBytes(t, "filter-items.json")
	srv := fixtureServer(t, map[string][]byte{"/filter-items": body})
	defer srv.Close()

	groups, err := newProvider(t, srv).Filters(context.Background(), 1)
	if err != nil {
		t.Fatalf("Filters: %v", err)
	}
	byKey := map[string][]string{}
	for _, g := range groups {
		byKey[g.Key] = g.Values
	}
	if len(byKey["genre"]) == 0 || len(byKey["year"]) == 0 {
		t.Fatalf("genre/year missing from %+v", byKey)
	}
	if byKey["genre"][1] != "Action" {
		t.Fatalf("genre values = %v, want Action second", byKey["genre"])
	}
	if byKey["year"][1] != "2026" {
		t.Fatalf("year values = %v, want 2026 second", byKey["year"])
	}
}

func TestClassifyLockout(t *testing.T) {
	cases := []struct {
		status  int
		message string
		want    bool
	}{
		{403, "forbidden", true},
		{451, "unavailable", true},
		{200, "Not available in your region", true},
		{0, "moviebox: no playable source: play-info returned only the anti-piracy decoy", false},
		{404, "not found", false},
	}
	for _, tc := range cases {
		err := ClassifyLockout(tc.status, tc.message, "IN")
		if (err != nil) != tc.want {
			t.Errorf("ClassifyLockout(%d, %q) = %v, want error %v", tc.status, tc.message, err, tc.want)
		}
		if err != nil && !IsRegionLocked(err) {
			t.Errorf("ClassifyLockout(%d) not recognised by IsRegionLocked", tc.status)
		}
	}
}

func TestProviderRefusalIsRegionLocked(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/play-info") {
			w.WriteHeader(http.StatusForbidden)
			return
		}
		http.NotFound(w, r)
	}))
	defer srv.Close()

	p := New(session.New(session.Config{Hosts: []string{srv.URL}, Region: "US"}))
	_, err := p.Stream(context.Background(), "1", 1, 1)
	var locked *RegionLockedError
	if !errors.As(err, &locked) {
		t.Fatalf("Stream error = %v, want RegionLockedError", err)
	}
	if locked.Region != "US" || locked.Status != http.StatusForbidden {
		t.Fatalf("locked = %+v", locked)
	}
}
