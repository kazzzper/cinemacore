package thenkiri

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/resources"
)

func testDetector(t *testing.T, withEpisode bool) *Detector {
	t.Helper()
	search, err := os.ReadFile("testdata/wp-search.json")
	if err != nil {
		t.Fatal(err)
	}
	post, err := os.ReadFile("testdata/post.html")
	if err != nil {
		t.Fatal(err)
	}
	if withEpisode {
		post = []byte(`<a href="https://downloadwella.com/code/Some.Show.S01E02.1080p.WEB-DL.mkv.html">x</a>`)
	}
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			if withEpisode {
				_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/show/","title":{"rendered":"Some Show (2026) | Download"}}]`))
				return
			}
			_, _ = w.Write([]byte(strings.ReplaceAll(string(search), "https://thenkiri.com", srv.URL)))
		case strings.HasPrefix(r.URL.Path, "/the-cat-in-the-hat-2026"):
			_, _ = w.Write(post)
		case r.URL.Path == "/show/":
			_, _ = w.Write(post)
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL
	return d
}

func TestFind_Movie(t *testing.T) {
	d := testDetector(t, false)
	items, err := d.Find(context.Background(), resources.Request{Title: "The Cat in the Hat", Year: 2026})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 1 {
		t.Fatalf("got %d items, want 1: %#v", len(items), items)
	}
	it := items[0]
	if it.Kind != models.KindDownload || it.Provider != ID || it.URL == "" {
		t.Errorf("unexpected resource: %#v", it)
	}
	if it.ResourceID != "thenkiri:REDACTEDCODE/The.Cat.In.The.Hat.(THENKIRI.COM).2026.WEBRip.DOWNLOADED.FROM.THENKIRI.COM.mkv.html" {
		t.Errorf("unexpected resourceId %q", it.ResourceID)
	}
	if strings.Contains(it.URL, "dwbe") {
		t.Errorf("URL must be the gate page, not the direct link: %q", it.URL)
	}
	if it.Quality != "WEBRip" {
		t.Errorf("sample name has no resolution; source fallback should be WEBRip, got %q", it.Quality)
	}
	if it.Name != "The.Cat.In.The.Hat.(THENKIRI.COM).2026.WEBRip.DOWNLOADED.FROM.THENKIRI.COM.mkv" {
		t.Errorf("unexpected name %q", it.Name)
	}
}

func TestTitleMatches_SpacedCatalogTitle(t *testing.T) {
	if !titleMatches("VisionQuest S01 (Complete)", "Vision Quest") {
		t.Fatal("spaced catalog title should match the joined post title")
	}
	if !titleMatches("VisionQuest", "Vision Quest") {
		t.Fatal("spaced catalogue title should match the joined post title")
	}
}

func TestFind_SpacedTitleMatchesJoinedPostTitle(t *testing.T) {
	var queries []string
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			queries = append(queries, r.URL.Query().Get("search"))
			_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/visionquest/","title":{"rendered":"VisionQuest S01 (Complete) | TV Series"}}]`))
		case r.URL.Path == "/visionquest/":
			_, _ = w.Write([]byte(`<a href="https://downloadwella.com/c1/VisionQuest.S01E01.(THENKIRI.COM).mkv.html">1</a>`))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL

	items, err := d.Find(context.Background(), resources.Request{Title: "Vision Quest"})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(queries) == 0 || queries[0] != "Vision Quest" {
		t.Fatalf("first WordPress query = %#v, want Vision Quest", queries)
	}
	if len(items) != 1 {
		t.Fatalf("got %d items, want 1: %#v", len(items), items)
	}
	if items[0].Quality != "MKV" {
		t.Errorf("quality = %q, want MKV fallback", items[0].Quality)
	}
	if items[0].Season != 1 || items[0].Episode != 1 {
		t.Errorf("season/episode = %d/%d, want 1/1", items[0].Season, items[0].Episode)
	}
}

func TestFileQuality_FallbackLabels(t *testing.T) {
	cases := map[string]string{
		"Some.Show.S01E01.1080p.WEB-DL.mkv":  "1080p",
		"Movie.2026.WEBRip.mkv":              "WEBRip",
		"VisionQuest.S01E01.(NKIRI.COM).mkv": "MKV",
		"clip":                               "",
	}
	for input, want := range cases {
		if got := fileQuality(input); got != want {
			t.Errorf("fileQuality(%q) = %q, want %q", input, got, want)
		}
	}
}

func TestFind_YearMismatch_Empty(t *testing.T) {
	d := testDetector(t, false)
	items, err := d.Find(context.Background(), resources.Request{Title: "The Cat in the Hat", Year: 2003})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 0 {
		t.Errorf("got %d items, want 0", len(items))
	}
}

func TestFind_EpisodeFilter(t *testing.T) {
	d := testDetector(t, true)
	items, err := d.Find(context.Background(), resources.Request{Title: "Some Show", Season: 1, Episode: 2})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 1 || items[0].Season != 1 || items[0].Episode != 2 || items[0].Quality != "1080p" {
		t.Fatalf("unexpected episode items: %#v", items)
	}
	items, err = d.Find(context.Background(), resources.Request{Title: "Some Show", Season: 1, Episode: 3})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 0 {
		t.Errorf("got %d items for a different episode, want 0", len(items))
	}
}

func TestFind_CacheReusesAnswer(t *testing.T) {
	d := testDetector(t, false)
	calls := 0
	d.client.Transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		calls++
		return http.DefaultTransport.RoundTrip(r)
	})
	req := resources.Request{Title: "The Cat in the Hat", Year: 2026}
	if _, err := d.Find(context.Background(), req); err != nil {
		t.Fatal(err)
	}
	first := calls
	if _, err := d.Find(context.Background(), req); err != nil {
		t.Fatal(err)
	}
	if calls != first {
		t.Errorf("second call hit the network (%d -> %d)", first, calls)
	}
}

func TestFind_RetryOnceAfterRateLimit(t *testing.T) {
	d := testDetector(t, false)
	d.retryWait = 0
	attempts := 0
	base := d.client.Transport
	d.client.Transport = roundTripFunc(func(r *http.Request) (*http.Response, error) {
		attempts++
		if attempts == 1 {
			return &http.Response{
				StatusCode: http.StatusTooManyRequests,
				Header:     http.Header{},
				Body:       io.NopCloser(strings.NewReader("slow down")),
				Request:    r,
			}, nil
		}
		return base.RoundTrip(r)
	})
	items, err := d.Find(context.Background(), resources.Request{Title: "The Cat in the Hat", Year: 2026})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 1 || attempts < 2 {
		t.Fatalf("attempts=%d items=%d, want a retry and one item", attempts, len(items))
	}
}

func TestFind_SeasonOnlyAndSuffixTitle(t *testing.T) {
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/show/","title":{"rendered":"Some Show Season 1 (2026) | Download Complete"}}]`))
		case r.URL.Path == "/show/":
			_, _ = w.Write([]byte(
				`<a href="https://downloadwella.com/c1/Some.Show.S01E01.720p.mkv.html">1</a>` +
					`<a href="https://downloadwella.com/c2/Some.Show.S01E02.1080p.mkv.html">2</a>` +
					`<a href="https://downloadwella.com/c3/Some.Show.S02E01.1080p.mkv.html">3</a>`,
			))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL

	items, err := d.Find(context.Background(), resources.Request{Title: "Some Show", Season: 1})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("got %d items, want 2 S01 episodes: %#v", len(items), items)
	}
}

func TestFind_PostFailureNotCached(t *testing.T) {
	failPost := true
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/show/","title":{"rendered":"Some Show (2026) | Download"}}]`))
		case r.URL.Path == "/show/":
			if failPost {
				http.Error(w, "boom", http.StatusBadGateway)
				return
			}
			_, _ = w.Write([]byte(`<a href="https://downloadwella.com/c1/Some.Show.S01E01.1080p.mkv.html">1</a>`))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL

	if _, err := d.Find(context.Background(), resources.Request{Title: "Some Show", Year: 2026}); err == nil {
		t.Fatal("expected error when post fetch fails")
	}
	failPost = false
	items, err := d.Find(context.Background(), resources.Request{Title: "Some Show", Year: 2026})
	if err != nil {
		t.Fatalf("second Find after recovery: %v", err)
	}
	if len(items) != 1 {
		t.Fatalf("got %d items, want 1", len(items))
	}
}

func TestSearchQueries_YearAndDubTag(t *testing.T) {
	got := searchQueries("VisionQuest [Hindi]", 2026, 0, 0)
	want := []string{"VisionQuest 2026", "VisionQuest"}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Fatalf("queries = %#v, want %#v", got, want)
	}
	if !titleMatches("VisionQuest", "VisionQuest [Hindi]") {
		t.Fatal("bracketed dub tag should not block a title match")
	}
	got = searchQueries("Some Show [English]", 0, 2, 0)
	want = []string{"Some Show Season 2", "Some Show"}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Fatalf("season queries = %#v, want %#v", got, want)
	}
}

func TestFind_YearFallbackAndRelevanceOrder(t *testing.T) {
	var queries []string
	var orderBy string
	var postFetched bool
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			q := r.URL.Query().Get("search")
			queries = append(queries, q)
			orderBy = r.URL.Query().Get("orderby")
			if strings.Contains(q, "1972") {
				// Simulate WordPress date-ordered results burying the movie.
				_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/other/","title":{"rendered":"Other Show (2026) | Download"}}]`))
				return
			}
			_, _ = w.Write([]byte(`[{"id":2,"link":"` + srv.URL + `/godfather/","title":{"rendered":"The Godfather (1972) | Download Hollywood Movie"}}]`))
		case r.URL.Path == "/godfather/":
			postFetched = true
			_, _ = w.Write([]byte(`<a href="https://downloadwella.com/code/The.Godfather.1972.mkv.html">dl</a>`))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL

	items, err := d.Find(context.Background(), resources.Request{Title: "The Godfather", Year: 1972})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 1 || !postFetched {
		t.Fatalf("items=%#v postFetched=%v", items, postFetched)
	}
	if orderBy != "relevance" {
		t.Errorf("orderby = %q, want relevance", orderBy)
	}
	if len(queries) != 2 || queries[0] != "The Godfather 1972" || queries[1] != "The Godfather" {
		t.Errorf("queries = %#v", queries)
	}
}

func TestSearchTerm_ApostrophesAndTitleSeason(t *testing.T) {
	got := searchQueries("You Can’t Leave", 2026, 0, 0)
	want := []string{"You Cant Leave 2026", "You Cant Leave"}
	if strings.Join(got, "|") != strings.Join(want, "|") {
		t.Fatalf("queries = %#v, want %#v", got, want)
	}
	if !titleMatches("True to the Game: Quadir’s Redemption", "True to the Game: Quadirs Redemption") {
		t.Fatal("apostrophes should not block a title match")
	}
	if got, ok := postSeason("On Your Ground S02 (Episode 1 & 2 Added) | Korean Drama"); !ok || got != 2 {
		t.Fatalf("postSeason = %d, %v, want 2", got, ok)
	}
	if got, ok := postSeason("Some Show Season 1 (2026) | Download"); !ok || got != 1 {
		t.Fatalf("postSeason = %d, %v, want 1", got, ok)
	}
}

func TestFind_WetafilesHostAndTitleSeasonOverride(t *testing.T) {
	var srv *httptest.Server
	srv = httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case strings.HasPrefix(r.URL.Path, "/wp-json/wp/v2/posts"):
			_, _ = w.Write([]byte(`[{"id":1,"link":"` + srv.URL + `/show/","title":{"rendered":"On Your Ground S02 (Episode 1 & 2 Added) | Korean Drama"}}]`))
		case r.URL.Path == "/show/":
			_, _ = w.Write([]byte(
				`<a href="https://wetafiles.com/abc/On.Your.Ground.S01E01.(NKIRI.COM).mkv.html">1</a>` +
					`<a href="https://wetafiles.com/def/On.Your.Ground.S01E02.(NKIRI.COM).mkv.html">2</a>`,
			))
		default:
			http.NotFound(w, r)
		}
	}))
	t.Cleanup(srv.Close)
	d := New(srv.Client())
	d.base = srv.URL

	items, err := d.Find(context.Background(), resources.Request{Title: "On Your Ground", Season: 2})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("got %d items, want 2: %#v", len(items), items)
	}
	for i, item := range items {
		if item.Season != 2 || item.Episode != i+1 {
			t.Errorf("item[%d] = season %d episode %d, want 2/%d", i, item.Season, item.Episode, i+1)
		}
		if !strings.Contains(item.URL, "wetafiles.com") {
			t.Errorf("item[%d] url = %q, want wetafiles host", i, item.URL)
		}
	}
}

type roundTripFunc func(*http.Request) (*http.Response, error)

func (f roundTripFunc) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
