// Package server exposes the catalog over HTTP. It is transport only: all
// logic lives in core.
package server

import (
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"strconv"
	"time"

	"github.com/solo12345689/cinemacore/core/addons/livetv"
	"github.com/solo12345689/cinemacore/core/catalog"
	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/provider"
	"github.com/solo12345689/cinemacore/core/resources"
	"github.com/solo12345689/cinemacore/core/session"
)

// Server is the HTTP surface for the catalog.
type Server struct {
	cat       *catalog.Catalog
	version   string
	specPath  string
	log       *slog.Logger
	session   *session.Client
	resources *resources.Registry
}

// Options configures a Server.
type Options struct {
	Catalog  *catalog.Catalog
	Version  string
	SpecPath string
	Logger   *slog.Logger
	// Session backs the opt-in add-on routes; nil leaves the routes unmounted.
	Session *session.Client
	// Resources backs the opt-in resource detector route; nil or empty leaves
	// the route unmounted.
	Resources *resources.Registry
}

// New builds a Server.
func New(o Options) *Server {
	if o.Logger == nil {
		o.Logger = slog.New(slog.NewTextHandler(os.Stderr, nil))
	}
	return &Server{cat: o.Catalog, version: o.Version, specPath: o.SpecPath, log: o.Logger, session: o.Session, resources: o.Resources}
}

// Handler returns the routed HTTP handler.
func (s *Server) Handler() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", s.health)
	mux.HandleFunc("GET /version", s.versionHandler)
	mux.HandleFunc("GET /openapi.json", s.openapi)
	mux.HandleFunc("GET /v1/home", s.home)
	mux.HandleFunc("GET /v1/search", s.search)
	mux.HandleFunc("GET /v1/search/suggestions", s.suggestions)
	mux.HandleFunc("GET /v1/rankings", s.rankings)
	mux.HandleFunc("GET /v1/search/trending", s.trending)
	mux.HandleFunc("GET /v1/detail/{id}", s.detail)
	mux.HandleFunc("GET /v1/detail/{id}/seasons", s.seasons)
	mux.HandleFunc("GET /v1/detail/{id}/related", s.related)
	mux.HandleFunc("GET /v1/discovery", s.discovery)
	mux.HandleFunc("GET /v1/subtitles/search", s.subtitleSearch)
	mux.HandleFunc("GET /v1/filters", s.filters)
	mux.HandleFunc("GET /v1/browse", s.browse)
	mux.HandleFunc("GET /v1/person", s.person)
	mux.HandleFunc("GET /v1/play", s.play)
	if livetv.Enabled() && s.session != nil {
		mux.HandleFunc("GET /v1/addons/live/countries", s.liveCountries)
		mux.HandleFunc("GET /v1/addons/live/channels", s.liveChannels)
		mux.HandleFunc("GET /v1/addons/live/channels/{id}", s.liveChannel)
	}
	if s.resources != nil && s.resources.Len() > 0 {
		mux.HandleFunc("GET /v1/resources", s.resourcesHandler)
	}
	return mux
}

// resourcesHandler answers with the files enabled detectors find. An empty
// list is a normal answer; the route exists only when a detector is enabled.
func (s *Server) resourcesHandler(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	title := q.Get("title")
	if title == "" {
		writeErr(w, http.StatusBadRequest, "missing_title", "query parameter title is required")
		return
	}
	year, err := intParam(q.Get("year"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_year", err.Error())
		return
	}
	season, err := intParam(q.Get("season"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_season", err.Error())
		return
	}
	episode, err := intParam(q.Get("episode"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_episode", err.Error())
		return
	}
	items, err := s.resources.Find(r.Context(), resources.Request{
		Title: title, Year: year, Season: season, Episode: episode, Kind: q.Get("kind"),
	})
	if err != nil {
		s.fail(w, "resources", err)
		return
	}
	if items == nil {
		items = []models.ResourceDetector{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

// discovery answers with an empty list when the provider has no curated feed.
func (s *Server) discovery(w http.ResponseWriter, r *http.Request) {
	items, err := s.cat.Discovery(r.Context())
	if err != nil {
		s.fail(w, "discovery", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

// subtitleSearch returns provider caption hits; an empty or failing search is
// a normal answer the client hides its field for.
func (s *Server) subtitleSearch(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query().Get("q")
	if q == "" {
		writeJSON(w, http.StatusOK, map[string]any{"items": []models.CaptionHit{}})
		return
	}
	items, err := s.cat.SearchSubtitles(r.Context(), q)
	if err != nil {
		s.fail(w, "subtitles/search", err)
		return
	}
	if items == nil {
		items = []models.CaptionHit{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) filters(w http.ResponseWriter, r *http.Request) {
	kind, err := intParam(r.URL.Query().Get("subjectType"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_subject_type", err.Error())
		return
	}
	groups, err := s.cat.Filters(r.Context(), kind)
	if err != nil {
		s.fail(w, "filters", err)
		return
	}
	if groups == nil {
		groups = []models.FilterGroup{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"groups": groups})
}

func (s *Server) browse(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	items, err := s.cat.Browse(r.Context(), models.FilterSelection{Genre: q.Get("genre"), Year: q.Get("year")})
	if err != nil {
		s.fail(w, "browse", err)
		return
	}
	if items == nil {
		items = []models.Subject{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) person(w http.ResponseWriter, r *http.Request) {
	name := r.URL.Query().Get("name")
	p, err := s.cat.Person(r.Context(), name)
	if err != nil {
		s.fail(w, "person", err)
		return
	}
	writeJSON(w, http.StatusOK, p)
}

func (s *Server) liveCountries(w http.ResponseWriter, r *http.Request) {
	items, err := livetv.New(s.session).Countries(r.Context())
	if err != nil {
		s.fail(w, "addons/live/countries", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) liveChannels(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	page, err := intParam(q.Get("page"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_page", err.Error())
		return
	}
	out, err := livetv.New(s.session).Channels(r.Context(), q.Get("country"), page)
	if err != nil {
		s.fail(w, "addons/live/channels", err)
		return
	}
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) liveChannel(w http.ResponseWriter, r *http.Request) {
	ch, err := livetv.New(s.session).Channel(r.Context(), r.PathValue("id"))
	if err != nil {
		s.fail(w, "addons/live/channel", err)
		return
	}
	livetv.LogChannel(s.log, ch)
	writeJSON(w, http.StatusOK, ch)
}

func (s *Server) health(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

func (s *Server) versionHandler(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, map[string]string{"version": s.version})
}

func (s *Server) openapi(w http.ResponseWriter, _ *http.Request) {
	b, err := os.ReadFile(s.specPath)
	if err != nil {
		writeErr(w, http.StatusNotFound, "spec_unavailable", err.Error())
		return
	}
	w.Header().Set("Content-Type", "application/yaml")
	w.Header().Set("X-API-Version", "1")
	w.Write(b)
}

func (s *Server) home(w http.ResponseWriter, r *http.Request) {
	page, err := s.cat.Home(r.Context())
	if err != nil {
		s.fail(w, "home", err)
		return
	}
	writeJSON(w, http.StatusOK, page)
}

func (s *Server) search(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query().Get("q")
	if q == "" {
		writeErr(w, http.StatusBadRequest, "missing_query", "query parameter q is required")
		return
	}
	items, err := s.cat.Search(r.Context(), q)
	if err != nil {
		s.fail(w, "search", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) detail(w http.ResponseWriter, r *http.Request) {
	sub, err := s.cat.Detail(r.Context(), r.PathValue("id"))
	if err != nil {
		s.fail(w, "detail", err)
		return
	}
	writeJSON(w, http.StatusOK, sub)
}

// rankings answers with an empty list when the provider has no ranked list;
// the screen renders an empty state rather than an error for that.
func (s *Server) rankings(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	page, err := intParam(q.Get("page"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_page", err.Error())
		return
	}
	out, err := s.cat.Rankings(r.Context(), q.Get("category"), page)
	if err != nil {
		s.fail(w, "rankings", err)
		return
	}
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) trending(w http.ResponseWriter, r *http.Request) {
	words, err := s.cat.HotSearches(r.Context())
	if err != nil {
		s.fail(w, "trending", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": words})
}

// related answers with an empty list when the provider models no relations;
// "nothing similar" is a real answer, not a 404 or an error.
func (s *Server) related(w http.ResponseWriter, r *http.Request) {
	items, err := s.cat.Related(r.Context(), r.PathValue("id"))
	if err != nil {
		s.fail(w, "related", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

func (s *Server) seasons(w http.ResponseWriter, r *http.Request) {
	seasons, err := s.cat.Seasons(r.Context(), r.PathValue("id"))
	if err != nil {
		s.fail(w, "seasons", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"seasons": seasons})
}

func (s *Server) play(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	id := q.Get("subjectId")
	if id == "" {
		writeErr(w, http.StatusBadRequest, "missing_subject", "query parameter subjectId is required")
		return
	}
	season, err := intParam(q.Get("season"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_season", err.Error())
		return
	}
	episode, err := intParam(q.Get("episode"))
	if err != nil {
		writeErr(w, http.StatusBadRequest, "invalid_episode", err.Error())
		return
	}
	info, err := s.cat.Play(r.Context(), id, season, episode)
	if err != nil {
		s.fail(w, "play", err)
		return
	}
	writeJSON(w, http.StatusOK, info)
}

func (s *Server) suggestions(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query().Get("q")
	if q == "" {
		writeErr(w, http.StatusBadRequest, "missing_query", "query parameter q is required")
		return
	}
	items, err := s.cat.Suggestions(r.Context(), q)
	if err != nil {
		s.fail(w, "suggestions", err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"items": items})
}

// intParam parses an optional non-negative integer query value; an absent or
// empty value is zero (movie semantics).
func intParam(raw string) (int, error) {
	if raw == "" {
		return 0, nil
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < 0 {
		return 0, fmt.Errorf("expected a non-negative integer, got %q", raw)
	}
	return n, nil
}

// fail maps a provider failure to an honest response. An unavailable source is
// an upstream answer we understood but cannot use — it must never be dressed up
// as a successful play payload.
func (s *Server) fail(w http.ResponseWriter, op string, err error) {
	s.log.Error("request failed", "op", op, "err", err)
	var locked interface {
		RegionLocked() bool
		LockedRegion() string
	}
	if errors.As(err, &locked) && locked.RegionLocked() {
		region := locked.LockedRegion()
		if region == "" {
			region = "this region"
		}
		writeErr(w, http.StatusUnavailableForLegalReasons, "region_locked", "Not available in "+region)
		return
	}
	if provider.IsUnavailable(err) {
		writeErr(w, http.StatusBadGateway, "stream_unavailable", err.Error())
		return
	}
	writeErr(w, http.StatusBadGateway, "upstream_error", err.Error())
}

// ListenAndServe runs the server with graceful shutdown handled by the caller.
func (s *Server) ListenAndServe(addr string) error {
	srv := &http.Server{
		Addr:              addr,
		Handler:           s.Handler(),
		ReadHeaderTimeout: 10 * time.Second,
	}
	s.log.Info("listening", "addr", addr)
	if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
		return err
	}
	return nil
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.Header().Set("X-API-Version", "1")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(v)
}

func writeErr(w http.ResponseWriter, status int, code, msg string) {
	writeJSON(w, status, map[string]string{"code": code, "message": msg})
}
