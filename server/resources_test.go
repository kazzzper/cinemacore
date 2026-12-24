package server

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/solo12345689/cinemacore/core/catalog"
	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/resources"
)

type stubResourceDetector struct {
	items []models.ResourceDetector
	err   error
}

func (stubResourceDetector) ID() string { return "stub" }
func (s stubResourceDetector) Find(context.Context, resources.Request) ([]models.ResourceDetector, error) {
	return s.items, s.err
}

func resourceServer(d resources.Detector) http.Handler {
	return New(Options{
		Catalog:   catalog.New(stubProvider{}),
		Version:   "test",
		SpecPath:  "../contracts/openapi.yaml",
		Resources: resources.NewRegistry(nil, d),
	}).Handler()
}

func TestResources_MountedWhenEnabled(t *testing.T) {
	h := resourceServer(stubResourceDetector{items: []models.ResourceDetector{{
		ResourceID: "thenkiri:code/file.mkv", Name: "file.mkv", Provider: "thenkiri",
		Kind: models.KindDownload, URL: "https://downloadwella.com/code/file.mkv.html",
	}}})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/resources?title=Dune&year=2021", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200: %s", rec.Code, rec.Body.String())
	}
	var body struct {
		Items []models.ResourceDetector `json:"items"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if len(body.Items) != 1 || body.Items[0].Kind != models.KindDownload {
		t.Fatalf("unexpected body: %s", rec.Body.String())
	}
}

func TestResources_EmptyIs200(t *testing.T) {
	h := resourceServer(stubResourceDetector{})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/resources?title=Unknown", nil))
	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if got := rec.Body.String(); got != "{\"items\":[]}\n" {
		t.Errorf("body = %q, want an empty list", got)
	}
}

func TestResources_MissingTitle400(t *testing.T) {
	h := resourceServer(stubResourceDetector{})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/resources", nil))
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want 400", rec.Code)
	}
}

func TestResources_AllDetectorsFail502(t *testing.T) {
	h := resourceServer(stubResourceDetector{err: errors.New("upstream down")})
	rec := httptest.NewRecorder()
	h.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/resources?title=Dune", nil))
	if rec.Code != http.StatusBadGateway {
		t.Fatalf("status = %d, want 502", rec.Code)
	}
}

func TestResources_NotMountedWhenOff(t *testing.T) {
	rec := httptest.NewRecorder()
	newTestServer().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/v1/resources?title=Dune", nil))
	if rec.Code != http.StatusNotFound {
		t.Fatalf("status = %d, want 404 when disabled", rec.Code)
	}
}
