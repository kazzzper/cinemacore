// Package moviebox adapts the MovieBox gateway to the provider contract.
//
// The gateway wire shapes (documented independently in
// moviebox-internal-api/OFFICIAL_API_DOCUMENTATION.md and verified against the
// live cluster) differ from the contract DTOs, so this adapter owns the mapping
// and core/models stays gateway-free.
package moviebox

import (
	"context"
	"crypto/md5"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"strconv"
	"strings"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/session"
)

// errNoData marks an envelope whose data payload is empty/absent.
var errNoData = errors.New("moviebox: empty data")

// getListBody mirrors the reference GetListRequest for the main home tab
// (categoryId 1, page 1, page size 24).
const getListBody = `{"categoryId":1,"page":1,"pageSize":24}`

// homeTabID is the "Main Home / Feed" tab id (OFFICIAL_API_DOCUMENTATION.md §8).
const homeTabID = "1"

// tvHostPool is the TV BFF host pool; tv.aoneroom.com is the primary and the
// mobile hosts keep the rung alive when the TV edge is down.
var tvHostPool = []string{
	"https://tv.aoneroom.com",
	"https://api6.aoneroom.com",
	"https://api4sg.aoneroom.com",
	"https://api.inmoviebox.com",
}

// Provider talks to the MovieBox BFF through a signed session.
type Provider struct {
	s      *session.Client
	tv     *session.Client
	region string
	h5     []string
}

// New returns a MovieBox provider over the given session client.
func New(s *session.Client) *Provider {
	region := s.Region()
	return &Provider{s: s, tv: newTVClient(s), region: region, h5: newH5Domains(s)}
}

// newH5Domains picks the H5 web BFF domain pool: the live edges in
// production, or the caller's hosts when the mobile session points at a
// loopback stub, so tests never reach the real network.
func newH5Domains(s *session.Client) []string {
	for _, h := range s.Hosts() {
		if strings.Contains(h, "aoneroom.com") || strings.Contains(h, "inmoviebox.com") {
			return h5DomainPool
		}
	}
	return s.Hosts()
}

// newTVClient builds the TV BFF session. The TV endpoints use their own
// identity (com.community.mbox.tv / 1.2.3.1113) and visitor-login route; the
// same signing secret and region apply. Tests that point the mobile session at
// a loopback stub reuse that host for TV rather than reaching the real edge.
func newTVClient(s *session.Client) *session.Client {
	hosts := append([]string(nil), tvHostPool...)
	production := false
	for _, h := range s.Hosts() {
		if strings.Contains(h, "aoneroom.com") || strings.Contains(h, "inmoviebox.com") {
			production = true
			break
		}
	}
	if !production {
		hosts = append([]string(nil), s.Hosts()...)
	}
	region, _ := session.ResolveRegion(s.Region())
	tz := region.Timezone
	if tz == "" {
		tz = "UTC"
	}
	device := fmt.Sprintf("%x", md5.Sum([]byte("cinemacore-tv-"+region.Code)))
	clientInfo := fmt.Sprintf(
		`{"package_name":"com.community.mbox.tv","version_name":"1.2.3.1113","version_code":50040022,"os":"android","os_version":"14","install_ch":"ps","device_id":"%s","install_store":"ps","gaid":"","brand":"Google","model":"TV","system_language":"en","net":"wifi","region":"%s","timezone":"%s","sp_code":"404"}`,
		device, region.Code, tz,
	)
	return session.New(session.Config{
		Hosts:         hosts,
		UserAgent:     "com.community.mbox.tv/50040022 (Linux; U; Android 14; en_US; TV; Build/UP1A.231005.007; Cronet/135.0.7012.3)",
		ClientInfo:    clientInfo,
		Region:        region.Code,
		AppVersion:    "1.2.3.1113",
		GuestPath:     "/wefeed-tv-bff/user/visitor-login",
		RetryNotFound: true,
	})
}

// Name identifies this provider.
func (p *Provider) Name() string { return "moviebox" }

// Home returns the landing rails, one Section per upstream rail.
//
// The Kotlin reference app posts home/v2/get-list, but that route answers 404 on
// every live gateway host (api6/api5/api/api.inmoviebox.com, checked 2026-10-17,
// no body); the reference's own proxy resolves it to
// tab-operating?tabId=<categoryId> (LocalMovieBoxServer.kt:1067-1120), which is
// the live multi-rail layout. We try the documented route first in case a
// cluster serves it, then its resolution, then the single ranked daily feed as a
// last resort.
func (p *Provider) Home(ctx context.Context) (models.Page, error) {
	var list homeRails
	if err := p.call(ctx, http.MethodPost, "/home/v2/get-list", getListBody, &list); err == nil {
		if sections := list.sections(); len(sections) > 0 {
			return models.Page{Sections: sections}, nil
		}
	}
	var tabs homeRails
	if err := p.call(ctx, http.MethodGet, "/wefeed-mobile-bff/tab-operating?"+query("page", "1", "tabId", homeTabID, "version", ""), "", &tabs); err == nil {
		if sections := tabs.sections(); len(sections) > 0 {
			return models.Page{Sections: sections}, nil
		}
	}
	// daily-movie-rec is one ranked feed, not labelled rows, so it can only ever
	// be a single rail; it keeps /v1/home answering when the layout is down.
	var daily itemsPage
	if err := p.call(ctx, http.MethodPost, "/wefeed-mobile-bff/subject-api/daily-movie-rec", `{"page":1,"pageSize":20}`, &daily); err != nil {
		return models.Page{}, err
	}
	return models.Page{Sections: []models.Section{{Title: "Top Picks", Items: mapSubjects(daily.Items)}}}, nil
}

// Search returns subjects matching query.
func (p *Provider) Search(ctx context.Context, q string) ([]models.Subject, error) {
	body, _ := json.Marshal(map[string]any{"keyword": q, "q": q, "type": 0, "page": 1, "pageSize": 20})
	var out itemsPage
	if err := p.call(ctx, http.MethodPost, "/wefeed-mobile-bff/subject-api/search", string(body), &out); err != nil {
		return nil, err
	}
	return mapSubjects(out.Items), nil
}

// Detail returns one subject.
func (p *Provider) Detail(ctx context.Context, id string) (models.Subject, error) {
	var out wireSubject
	path := "/wefeed-mobile-bff/subject-api/get?" + query("subjectId", id)
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return models.Subject{}, err
	}
	return out.toSubject(), nil
}

// Rankings returns one page of the ranked list plus the categories the route
// names. `category` is the provider's own id ("all" is the default).
func (p *Provider) Rankings(ctx context.Context, category string, page int) (models.Ranking, error) {
	if category == "" {
		category = "all"
	}
	if page < 1 {
		page = 1
	}
	path := "/wefeed-mobile-bff/tab/ranking-list?" + query(
		"tabId", "1", "categoryType", category, "page", strconv.Itoa(page), "perPage", "20",
	)
	var out rankingPage
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return models.Ranking{}, err
	}
	return models.Ranking{
		Category:   category,
		Categories: out.categories(),
		Items:      out.subjects(),
	}, nil
}

// HotSearches returns the words the gateway is currently trending.
func (p *Provider) HotSearches(ctx context.Context) ([]string, error) {
	var out wireSuggest
	if err := p.call(ctx, http.MethodGet, "/wefeed-mobile-bff/subject-api/search-rank", "", &out); err != nil {
		return nil, err
	}
	words := make([]string, 0, len(out.Items))
	for _, item := range out.Items {
		if word := strings.TrimSpace(item.Word); word != "" {
			words = append(words, word)
		}
	}
	return words, nil
}

// Related returns the titles the gateway groups with id.
//
// The route answers with a mixed list: most entries wrap the subject
// (`{"subject":{…}}`), a few types are flat. `tabSubject` already accepts both,
// so the decoder is shared rather than duplicated here.
func (p *Provider) Related(ctx context.Context, id string) ([]models.Subject, error) {
	body, _ := json.Marshal(map[string]string{"subjectId": id})
	var out relatedPage
	if err := p.call(ctx, http.MethodPost, "/wefeed-mobile-bff/subject-api/play-related-rec", string(body), &out); err != nil {
		return nil, err
	}
	return out.subjects(), nil
}

// Episodes expands the season/episode tree for a series, enriched with the
// per-episode durations that only the resource listing carries.
func (p *Provider) Episodes(ctx context.Context, id string) ([]models.Episode, error) {
	return p.episodesWithDurations(ctx, id)
}

// Stream resolves a playback source, recovering the real manifest from the
// gateway's anti-piracy decoy where the references do.
func (p *Provider) Stream(ctx context.Context, id string, season, episode int) (models.Stream, error) {
	return p.resolveStream(ctx, id, season, episode)
}

// Subtitles returns external caption tracks for one episode. Captions are keyed
// by a resourceId, and the title payload's resourceDetectors name only the
// title's first upload — episode 1 of a series — so for episodes we resolve the
// playing episode's own id from the per-title resource listing first.
func (p *Provider) Subtitles(ctx context.Context, id string, season, episode int) ([]models.Subtitle, error) {
	rid := ""
	if episode > 0 {
		rid = p.captionResourceID(ctx, id, season, episode)
	}
	if rid == "" {
		detail, err := p.Detail(ctx, id)
		if err != nil {
			return nil, err
		}
		rid = firstResourceID(detail.ResourceDetectors)
	}
	if rid == "" {
		return nil, nil
	}
	params := []string{"subjectId", id, "resourceId", rid}
	if episode > 0 {
		params = append(params, "episode", strconv.Itoa(episode))
	}
	var out wireCaptions
	path := "/wefeed-mobile-bff/subject-api/get-ext-captions?" + query(params...)
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return nil, err
	}
	subs := make([]models.Subtitle, 0, len(out.ExtCaptions))
	for _, c := range out.ExtCaptions {
		subs = append(subs, models.Subtitle{Lang: c.lang(), URL: c.URL, Format: captionFormat(c.URL)})
	}
	return subs, nil
}

// captionResourceID narrows the per-title resource listing to the playing
// episode and returns its resourceId. An empty result means "no listing entry",
// which callers treat as "fall back to the title detector".
func (p *Provider) captionResourceID(ctx context.Context, id string, season, episode int) string {
	items, ok := p.resources(ctx, id, season, episode)
	if !ok {
		return ""
	}
	for _, it := range items {
		if it.Ep == episode && (season <= 0 || it.Se == season) && it.ResourceID != "" {
			return it.ResourceID
		}
	}
	return ""
}

// Suggest returns type-ahead terms for a query from the gateway's suggester.
func (p *Provider) Suggest(ctx context.Context, q string) ([]string, error) {
	var out wireSuggest
	path := "/wefeed-mobile-bff/subject-api/search-suggest?" + query("keyword", q)
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return nil, err
	}
	terms := make([]string, 0, len(out.Items))
	for _, it := range out.Items {
		if it.Word != "" {
			terms = append(terms, it.Word)
		}
	}
	return terms, nil
}

// Discovery returns the provider's curated list (the reference server's
// get_discovery). The route pages at nine items per request on the live
// cluster even when a larger size is asked for, so the page size here is a
// request hint, not a promise.
func (p *Provider) Discovery(ctx context.Context) ([]models.Subject, error) {
	var out itemsPage
	if err := p.call(ctx, http.MethodPost, "/wefeed-mobile-bff/subject-api/daily-movie-rec", `{"page":1,"pageSize":20}`, &out); err != nil {
		return nil, err
	}
	return mapSubjects(out.Items), nil
}

// SearchSubtitles queries the provider's caption search by free text.
func (p *Provider) SearchSubtitles(ctx context.Context, q string) ([]models.CaptionHit, error) {
	q = strings.TrimSpace(q)
	if q == "" {
		return nil, nil
	}
	var out wireSubtitleSearch
	path := "/wefeed-mobile-bff/subject-api/subtitle-search?" + query("q", q)
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return nil, err
	}
	return out.hits(), nil
}

// Filters returns the provider's filter schema (genre, year, country, ...).
// subjectType 1 is movie; 0 lets the first type list answer.
func (p *Provider) Filters(ctx context.Context, subjectType int) ([]models.FilterGroup, error) {
	var out wireFilterSchema
	path := "/wefeed-mobile-bff/subject-api/filter-items?" + query("page", "1", "pageSize", "24")
	if err := p.call(ctx, http.MethodGet, path, "", &out); err != nil {
		return nil, err
	}
	return out.groups(subjectType), nil
}

// call performs one signed gateway request and unwraps the {code,message,data}
// envelope into out.
func (p *Provider) call(ctx context.Context, method, path, body string, out any) error {
	return p.callWith(ctx, p.s, method, path, body, out)
}

func (p *Provider) callWith(ctx context.Context, client *session.Client, method, path, body string, out any) error {
	raw, err := client.Do(ctx, method, path, body)
	if err != nil {
		return classifyError(err, p.region)
	}
	var env struct {
		Code    int             `json:"code"`
		Message string          `json:"message"`
		Data    json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(raw, &env); err != nil {
		return fmt.Errorf("moviebox: decode envelope: %w", err)
	}
	if env.Code != 0 {
		err := fmt.Errorf("moviebox: upstream code %d: %s", env.Code, env.Message)
		if lock := ClassifyLockout(0, env.Message, p.region); lock != nil {
			return lock
		}
		return err
	}
	if len(env.Data) == 0 || string(env.Data) == "null" {
		return errNoData
	}
	if err := json.Unmarshal(env.Data, out); err != nil {
		return fmt.Errorf("moviebox: decode data: %w", err)
	}
	return nil
}

// --- gateway wire types ---

type itemsPage struct {
	Items []wireSubject `json:"items"`
}

// rankingPage keeps its entries raw for the same reason as the layout rows:
// the list mixes wrapped and flat subjects, and an unknown row type must be
// skipped rather than failing the page.
type rankingPage struct {
	Items      []json.RawMessage `json:"items"`
	List       []json.RawMessage `json:"list"`
	Rankings   []json.RawMessage `json:"rankings"`
	Categories []struct {
		CategoryType string `json:"categoryType"`
		Title        string `json:"title"`
		Name         string `json:"name"`
	} `json:"categories"`
}

func (p rankingPage) subjects() []models.Subject {
	var out []models.Subject
	seen := map[string]bool{}
	appendRaw := func(raws []json.RawMessage) {
		for _, raw := range raws {
			var entry models.Subject
			var ok bool
			if s, found := tabSubject(raw, false); found {
				entry, ok = s.toSubject(), true
			} else if nested := rankSubjects(raw); len(nested) > 0 {
				if s, found := tabSubject(nested[0], false); found {
					entry, ok = s.toSubject(), true
				}
			}
			// One title can appear in two containers; the rail must not repeat it.
			if ok && entry.ID != "" && !seen[entry.ID] {
				seen[entry.ID] = true
				out = append(out, entry)
			}
		}
	}
	appendRaw(p.Items)
	appendRaw(p.List)
	appendRaw(p.Rankings)
	return out
}

func (p rankingPage) categories() []models.RankingCategory {
	var out []models.RankingCategory
	seen := map[string]bool{}
	for _, c := range p.Categories {
		id := strings.TrimSpace(c.CategoryType)
		title := strings.TrimSpace(firstNonEmpty(c.Title, c.Name))
		if id == "" || seen[id] {
			continue
		}
		seen[id] = true
		if title == "" {
			title = id
		}
		out = append(out, models.RankingCategory{ID: id, Title: title})
	}
	return out
}

// relatedPage keeps its entries raw because the list mixes wrapped and flat
// subjects; `items` is the container the live route observed.
type relatedPage struct {
	Items []json.RawMessage `json:"items"`
}

func (p relatedPage) subjects() []models.Subject {
	var out []models.Subject
	for _, raw := range p.Items {
		if s, ok := tabSubject(raw, false); ok {
			out = append(out, s.toSubject())
		}
	}
	return out
}

// homeRails is the layout envelope the home routes return: titled rows whose
// subjects sit in one of several containers. tab-operating labels the rows
// "items", the reference proxy's reshaped get-list labels them "list".
type homeRails struct {
	Items []json.RawMessage `json:"items"`
	List  []json.RawMessage `json:"list"`
}

// sections maps every row that resolves to at least one subject into a titled
// Section, preserving upstream order and dropping rows with no subject.
func (h homeRails) sections() []models.Section {
	var out []models.Section
	for _, rows := range [][]json.RawMessage{h.Items, h.List} {
		for _, raw := range rows {
			var r homeRow
			if json.Unmarshal(raw, &r) != nil {
				continue
			}
			if items := r.subjects(); len(items) > 0 {
				out = append(out, models.Section{Title: r.title(), Items: items})
			}
		}
	}
	return out
}

type homeRow struct {
	Title           string            `json:"title"`
	Name            string            `json:"name"`
	CustomData      *homeContainer    `json:"customData"`
	Banner          *homeContainer    `json:"banner"`
	RankingListData *homeContainer    `json:"rankingListData"`
	List            []json.RawMessage `json:"list"`
	Items           []json.RawMessage `json:"items"`
	Subjects        []json.RawMessage `json:"subjects"`
	MovieList       []json.RawMessage `json:"movieList"`
}

// homeContainer is a named sub-list: customData and rankingListData use
// "items", banner uses "banners".
type homeContainer struct {
	Items   []json.RawMessage `json:"items"`
	Banners []json.RawMessage `json:"banners"`
}

// subjects collects a row's subjects from every container the gateway uses.
// postData/playListData/liveList are deliberately ignored: they carry UGC posts
// and live-room entries keyed by their own id, not catalog subjects.
func (r homeRow) subjects() []models.Subject {
	var out []models.Subject
	appendRaw := func(raws []json.RawMessage, cards bool) {
		for _, raw := range raws {
			if s, ok := tabSubject(raw, cards); ok {
				out = append(out, s.toSubject())
			}
		}
	}
	if r.CustomData != nil {
		appendRaw(r.CustomData.Items, true)
	}
	if r.Banner != nil {
		appendRaw(r.Banner.Banners, true)
	}
	if r.RankingListData != nil {
		for _, raw := range r.RankingListData.Items {
			appendRaw(rankSubjects(raw), false)
		}
	}
	appendRaw(r.List, false)
	appendRaw(r.Items, false)
	appendRaw(r.Subjects, false)
	appendRaw(r.MovieList, false)
	return out
}

func (r homeRow) title() string {
	if t := firstNonEmpty(r.Title, r.Name); t != "" {
		return t
	}
	return "Section"
}

// rankSubjects unwraps a rankingListData entry, which nests its subjects under
// "subjects" instead of being one itself.
func rankSubjects(raw json.RawMessage) []json.RawMessage {
	var rank struct {
		Subjects []json.RawMessage `json:"subjects"`
	}
	if json.Unmarshal(raw, &rank) == nil && len(rank.Subjects) > 0 {
		return rank.Subjects
	}
	return []json.RawMessage{raw}
}

// tabSubject resolves one layout entry to a subject: either a wrapper
// ({"subject":{…}}) or the entry itself.
//
// cards marks the mixed containers (customData, banner), where the gateway
// reuses the card shape for things that are not catalog subjects. Every such
// card lacks a subjectType and carries a navigation id in subjectId instead:
// category teasers (/home/category), cast tiles (/movie/staff), UGC posts
// (/post/detailVideo), web promos. Resolving them would hand clients ids that
// Detail cannot answer.
func tabSubject(raw json.RawMessage, cards bool) (wireSubject, bool) {
	var wrap struct {
		Subject *wireSubject `json:"subject"`
	}
	s := wireSubject{}
	switch {
	case json.Unmarshal(raw, &wrap) == nil && wrap.Subject != nil:
		s = *wrap.Subject
	case json.Unmarshal(raw, &s) != nil:
		return wireSubject{}, false
	}
	if s.SubjectID == "" || (cards && s.SubjectType == 0) {
		return wireSubject{}, false
	}
	return s, true
}

type wireSubject struct {
	SubjectID         string         `json:"subjectId"`
	SubjectType       int            `json:"subjectType"`
	Kind              string         `json:"kind"`
	Title             string         `json:"title"`
	Name              string         `json:"name"`
	Description       string         `json:"description"`
	ReleaseDate       string         `json:"releaseDate"`
	Duration          string         `json:"duration"`
	DurationSeconds   int            `json:"durationSeconds"`
	Seconds           int            `json:"seconds"`
	Genre             string         `json:"genre"`
	Cover             wireImage      `json:"cover"`
	IMDBRating        string         `json:"imdbRatingValue"`
	SENum             int            `json:"seNum"`
	SeasonCount       int            `json:"seasonCount"`
	StaffList         []wireStaff    `json:"staffList"`
	Dubs              []wireDub      `json:"dubs"`
	ResourceDetectors []wireDetector `json:"resourceDetectors"`
}

type wireImage struct {
	URL string `json:"url"`
}

type wireStaff struct {
	Name      string `json:"name"`
	Character string `json:"character"`
	AvatarURL string `json:"avatarUrl"`
}

type wireDub struct {
	LanCode   string `json:"lanCode"`
	LanName   string `json:"lanName"`
	Original  bool   `json:"original"`
	SubjectID string `json:"subjectId"`
}

type wireDetector struct {
	Type       int    `json:"type"`
	ResourceID string `json:"resourceId"`
	Source     string `json:"source"`
}

type wireSeasonInfo struct {
	Seasons []wireSeason `json:"seasons"`
}

type wireSeason struct {
	Se    int    `json:"se"`
	MaxEp int    `json:"maxEp"`
	AllEp string `json:"allEp"`
}

type wirePlayInfo struct {
	Streams []wireStream `json:"streams"`
}

type wireStream struct {
	URL         string `json:"url"`
	Resolutions string `json:"resolutions"`
	Size        string `json:"size"`
	SignCookie  string `json:"signCookie"`
	Duration    int    `json:"duration"`
	Format      string `json:"format"`
	CodecName   string `json:"codecName"`
	ID          string `json:"id"`
	ResourceID  string `json:"resourceId"`
}

// wireTVPlayInfo is the TV BFF play-info payload: real streams arrive under
// resources[] as direct MP4s (resolution as "480p"), while streams[] mirrors
// the mobile shape on some hosts.
type wireTVPlayInfo struct {
	Streams   []wireStream     `json:"streams"`
	Resources []wireTVResource `json:"resources"`
}

type wireTVResource struct {
	URL          string `json:"url"`
	ResourceLink string `json:"resourceLink"`
	Resolution   any    `json:"resolution"`
	Resolutions  string `json:"resolutions"`
	Duration     int    `json:"duration"`
	Codec        string `json:"codec"`
	CodecName    string `json:"codecName"`
	SignCookie   string `json:"signCookie"`
	Se           int    `json:"se"`
	Ep           int    `json:"ep"`
	ResourceID   string `json:"resourceId"`
}

type wireCaptions struct {
	ExtCaptions []wireCaption `json:"extCaptions"`
}

type wireCaption struct {
	Lan     string `json:"lan"`
	LanName string `json:"lanName"`
	URL     string `json:"url"`
}

type wireSuggest struct {
	Items []struct {
		Word string `json:"word"`
	} `json:"items"`
}

// wireSubtitleSearch accepts both containers the reference server reads
// (items and list) and the field aliases the BFF uses across builds.
type wireSubtitleSearch struct {
	Items       []wireSubtitleHit `json:"items"`
	List        []wireSubtitleHit `json:"list"`
	ExtCaptions []wireCaption     `json:"extCaptions"`
}

type wireSubtitleHit struct {
	Title        string `json:"title"`
	Release      string `json:"release"`
	ReleaseName  string `json:"releaseName"`
	Lang         string `json:"lang"`
	Lan          string `json:"lan"`
	Language     string `json:"language"`
	LanName      string `json:"lanName"`
	LanguageName string `json:"languageName"`
	Name         string `json:"name"`
	URL          string `json:"url"`
	Link         string `json:"link"`
	Format       string `json:"format"`
}

func (w wireSubtitleSearch) hits() []models.CaptionHit {
	rows := w.Items
	if len(rows) == 0 {
		rows = w.List
	}
	out := make([]models.CaptionHit, 0, len(rows)+len(w.ExtCaptions))
	for _, h := range rows {
		u := firstNonEmpty(h.URL, h.Link)
		if u == "" {
			continue
		}
		lang := firstNonEmpty(h.Lang, h.Lan, h.Language)
		name := firstNonEmpty(h.LanName, h.LanguageName, h.Name)
		out = append(out, models.CaptionHit{
			Title:   firstNonEmpty(h.Title, h.Name),
			Lang:    lang,
			Name:    name,
			URL:     u,
			Format:  firstNonEmpty(h.Format, captionFormat(u)),
			Release: firstNonEmpty(h.Release, h.ReleaseName),
		})
	}
	for _, c := range w.ExtCaptions {
		if c.URL == "" {
			continue
		}
		out = append(out, models.CaptionHit{
			Lang: c.lang(), URL: c.URL, Format: captionFormat(c.URL),
		})
	}
	return out
}

type wireFilterSchema struct {
	TypeList []struct {
		SubjectType int `json:"subjectType"`
		Items       []struct {
			FilterType string   `json:"filterType"`
			FilterVals []string `json:"filterVals"`
			Title      string   `json:"title"`
		} `json:"items"`
	} `json:"typeList"`
}

func (w wireFilterSchema) groups(subjectType int) []models.FilterGroup {
	var out []models.FilterGroup
	for _, tl := range w.TypeList {
		if subjectType > 0 && tl.SubjectType != subjectType {
			continue
		}
		for _, it := range tl.Items {
			if it.FilterType == "" || len(it.FilterVals) == 0 {
				continue
			}
			title := it.Title
			if title == "" {
				title = it.FilterType
			}
			out = append(out, models.FilterGroup{Key: it.FilterType, Title: title, Values: it.FilterVals})
		}
	}
	return out
}

// --- mapping ---

func mapSubjects(in []wireSubject) []models.Subject {
	out := make([]models.Subject, 0, len(in))
	for _, w := range in {
		out = append(out, w.toSubject())
	}
	return out
}

func (w wireSubject) toSubject() models.Subject {
	s := models.Subject{
		ID:              w.SubjectID,
		Title:           firstNonEmpty(w.Title, w.Name),
		Poster:          httpsURL(w.Cover.URL),
		Year:            year(w.ReleaseDate),
		Rating:          parseFloat(w.IMDBRating),
		Kind:            firstNonEmpty(w.Kind, kindOf(w.SubjectType)),
		Synopsis:        w.Description,
		Genres:          splitList(w.Genre),
		DurationMinutes: durationMinutes(w.totalSeconds(), w.Duration),
		SeasonCount:     w.seasonTotal(),
	}
	for _, d := range w.Dubs {
		if d.LanName == "" {
			continue
		}
		s.Dubs = append(s.Dubs, d.LanName)
		if d.SubjectID != "" {
			s.DubOptions = append(s.DubOptions, models.Dub{
				SubjectID:    d.SubjectID,
				LanguageName: d.LanName,
				LanguageCode: d.LanCode,
				Original:     d.Original,
			})
		}
	}
	for _, st := range w.StaffList {
		s.Cast = append(s.Cast, models.CastMember{Name: st.Name, Role: st.Character, Avatar: st.AvatarURL})
	}
	for _, d := range w.ResourceDetectors {
		if d.ResourceID == "" {
			continue
		}
		name := d.Source
		if name == "" {
			name = "Resource"
		}
		s.ResourceDetectors = append(s.ResourceDetectors, models.ResourceDetector{ResourceID: d.ResourceID, Name: name})
	}
	return s
}

// episodes flattens season-info into one Episode per available episode number.
// allEp is the authoritative list when present (it can have gaps); otherwise
// every number up to maxEp is present.
func (w wireSeasonInfo) episodes(subjectID string) []models.Episode {
	var out []models.Episode
	for _, s := range w.Seasons {
		numbers := episodeNumbers(s.AllEp, s.MaxEp)
		for _, n := range numbers {
			out = append(out, models.Episode{SubjectID: subjectID, Season: s.Se, Number: n})
		}
	}
	return out
}

func (c wireCaption) lang() string {
	if c.LanName != "" {
		return c.LanName
	}
	return c.Lan
}

func firstResourceID(ds []models.ResourceDetector) string {
	for _, d := range ds {
		if d.ResourceID != "" {
			return d.ResourceID
		}
	}
	return ""
}

func firstNonEmpty(values ...string) string {
	for _, v := range values {
		if v != "" {
			return v
		}
	}
	return ""
}

// httpsURL promotes the protocol-relative asset URLs some endpoints return
// ("//pbcdn…") so clients do not resolve them against their own origin.
func httpsURL(u string) string {
	if strings.HasPrefix(u, "//") {
		return "https:" + u
	}
	return u
}

// totalSeconds prefers the feed's exact durationSeconds and falls back to the
// layout rows' "seconds".
func (w wireSubject) totalSeconds() int {
	if w.DurationSeconds > 0 {
		return w.DurationSeconds
	}
	return w.Seconds
}

// seasonTotal prefers the layout's seasonCount and falls back to the feed's seNum.
func (w wireSubject) seasonTotal() int {
	if w.SeasonCount > 0 {
		return w.SeasonCount
	}
	return w.SENum
}

func kindOf(subjectType int) string {
	switch subjectType {
	case 1:
		return "movie"
	case 2:
		return "series"
	case 10:
		return "game"
	default:
		return ""
	}
}

func year(releaseDate string) int {
	if len(releaseDate) >= 4 {
		if y, err := strconv.Atoi(releaseDate[:4]); err == nil {
			return y
		}
	}
	return 0
}

func parseFloat(s string) float64 {
	f, _ := strconv.ParseFloat(strings.TrimSpace(s), 64)
	return f
}

func splitList(s string) []string {
	if s == "" {
		return nil
	}
	parts := strings.Split(s, ",")
	out := make([]string, 0, len(parts))
	for _, p := range parts {
		if p = strings.TrimSpace(p); p != "" {
			out = append(out, p)
		}
	}
	return out
}

// durationMinutes prefers the exact second count and falls back to the human
// "1h 33m" string for payloads that omit it.
func durationMinutes(seconds int, human string) int {
	if seconds > 0 {
		return seconds / 60
	}
	human = strings.TrimSpace(human)
	if human == "" {
		return 0
	}
	total := 0
	num := ""
	for _, r := range human {
		switch {
		case r >= '0' && r <= '9':
			num += string(r)
		case r == 'h' || r == 'H':
			total += atoi(num) * 60
			num = ""
		case r == 'm' || r == 'M':
			total += atoi(num)
			num = ""
		}
	}
	return total
}

func atoi(s string) int {
	n, _ := strconv.Atoi(s)
	return n
}

func episodeNumbers(allEp string, maxEp int) []int {
	if allEp != "" {
		var out []int
		for _, p := range strings.Split(allEp, ",") {
			if n, err := strconv.Atoi(strings.TrimSpace(p)); err == nil && n > 0 {
				out = append(out, n)
			}
		}
		if len(out) > 0 {
			return out
		}
	}
	out := make([]int, 0, maxEp)
	for n := 1; n <= maxEp; n++ {
		out = append(out, n)
	}
	return out
}

func captionFormat(rawURL string) string {
	u, err := url.Parse(rawURL)
	if err != nil {
		return ""
	}
	path := u.Path
	if i := strings.LastIndex(path, "."); i >= 0 {
		return strings.ToLower(path[i+1:])
	}
	return ""
}

func query(kv ...string) string {
	v := url.Values{}
	for i := 0; i+1 < len(kv); i += 2 {
		v.Set(kv[i], kv[i+1])
	}
	return v.Encode()
}
