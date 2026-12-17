package stremio

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestNormalizeManifestURL(t *testing.T) {
	got, err := NormalizeManifestURL("https://v3-cinemeta.strem.io/")
	if err != nil || got != "https://v3-cinemeta.strem.io/manifest.json" {
		t.Fatalf("normalize = %q, %v", got, err)
	}
	if _, err := NormalizeManifestURL("ftp://x"); err == nil {
		t.Fatal("non-http manifest accepted")
	}
}

func TestManifestCatalogAndStreams(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.URL.Path {
		case "/manifest.json":
			_, _ = w.Write([]byte(`{"id":"com.cinemeta","version":"1.0.0","name":"Cinemeta","resources":["catalog","stream"],"types":["movie"],"catalogs":[{"type":"movie","id":"top","name":"Top"}]}`))
		case "/catalog/movie/top.json":
			_, _ = w.Write([]byte(`{"metas":[{"id":"tt1","type":"movie","name":"Alpha","poster":"https://cdn.invalid/a.jpg"},{"id":"","name":"Broken"}]}`))
		case "/stream/movie/tt1.json":
			_, _ = w.Write([]byte(`{"streams":[{"name":"Torrent","title":"1080p","infoHash":"abc"},{"name":"Web","title":"Stream 720p","url":"https://cdn.invalid/720.m3u8"},{"name":"Web","title":"Auto","url":"https://cdn.invalid/auto.m3u8"}]}`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	ctx := context.Background()
	m, err := FetchManifest(ctx, srv.Client(), srv.URL)
	if err != nil {
		t.Fatalf("FetchManifest: %v", err)
	}
	if !m.Supports("catalog") || len(m.Catalogs) != 1 || m.Catalogs[0].ID != "top" {
		t.Fatalf("manifest = %+v", m)
	}
	metas, err := Catalog(ctx, srv.Client(), m, "movie", "top")
	if err != nil || len(metas) != 1 || metas[0].ID != "tt1" {
		t.Fatalf("Catalog = %+v, %v", metas, err)
	}
	streams, err := Streams(ctx, srv.Client(), m, "movie", "tt1")
	if err != nil {
		t.Fatalf("Streams: %v", err)
	}
	if len(streams) != 2 {
		t.Fatalf("streams = %+v, want only HTTP URLs", streams)
	}
	if streams[0].Label != "720P" || streams[1].Label != "Web" {
		t.Fatalf("labels = %q, %q", streams[0].Label, streams[1].Label)
	}
}

func TestBrokenManifestRejected(t *testing.T) {
	if _, err := ParseManifest("https://a.invalid/manifest.json", []byte(`{}`)); err == nil {
		t.Fatal("empty manifest accepted")
	}
}
