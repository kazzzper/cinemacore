// Package catalog aggregates providers into one query surface: it merges
// search results and falls through to the next provider on failure.
package catalog

import (
	"context"
	"sort"

	"github.com/solo12345689/cinemacore/core/models"
	"github.com/solo12345689/cinemacore/core/provider"
)

// Catalog queries a set of providers.
type Catalog struct{ providers []provider.Provider }

// New builds a catalog over the given providers (order = fallback order).
func New(ps ...provider.Provider) *Catalog { return &Catalog{providers: ps} }

// Providers returns the configured providers.
func (c *Catalog) Providers() []provider.Provider { return c.providers }

// Home returns the first provider's homepage.
func (c *Catalog) Home(ctx context.Context) (models.Page, error) {
	return c.first(func(p provider.Provider) (models.Page, error) { return p.Home(ctx) })
}

// Search merges and dedupes results across all providers, sorted by title.
func (c *Catalog) Search(ctx context.Context, q string) ([]models.Subject, error) {
	seen := map[string]struct{}{}
	var out []models.Subject
	var firstErr error
	for _, p := range c.providers {
		items, err := p.Search(ctx, q)
		if err != nil {
			if firstErr == nil {
				firstErr = err
			}
			continue
		}
		for _, s := range items {
			if s.ID == "" {
				continue
			}
			if _, dup := seen[s.ID]; dup {
				continue
			}
			seen[s.ID] = struct{}{}
			out = append(out, s)
		}
	}
	if len(out) == 0 && firstErr != nil {
		return nil, firstErr
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Title < out[j].Title })
	return out, nil
}

// Detail returns the first provider that resolves id.
func (c *Catalog) Detail(ctx context.Context, id string) (models.Subject, error) {
	return c.first(func(p provider.Provider) (models.Subject, error) { return p.Detail(ctx, id) })
}

// Episodes returns the first provider that resolves id.
func (c *Catalog) Episodes(ctx context.Context, id string) ([]models.Episode, error) {
	return c.first(func(p provider.Provider) ([]models.Episode, error) { return p.Episodes(ctx, id) })
}

// Relateder is implemented by providers that model "more like this". It is an
// optional capability: a provider without relations is not a broken provider,
// and no surface should have to special-case it.
type Relateder interface {
	Related(ctx context.Context, id string) ([]models.Subject, error)
}

// Related returns the titles a provider groups with id.
//
// A provider that does not model relations answers with an empty list, which
// both apps render as "no rail". A failing provider falls through to the next
// one, so a source that is down does not take the rail with it.
func (c *Catalog) Related(ctx context.Context, id string) ([]models.Subject, error) {
	var lastErr error
	for _, p := range c.providers {
		r, ok := p.(Relateder)
		if !ok {
			continue
		}
		items, err := r.Related(ctx, id)
		if err == nil {
			return items, nil
		}
		lastErr = err
	}
	if lastErr != nil {
		return nil, lastErr
	}
	return nil, nil
}

// Rankinger is implemented by providers that publish a ranked list.
type Rankinger interface {
	Rankings(ctx context.Context, category string, page int) (models.Ranking, error)
}

// Trendinger is implemented by providers that publish trending search words.
type Trendinger interface {
	HotSearches(ctx context.Context) ([]string, error)
}

// Rankings returns the first provider that publishes a ranked list.
func (c *Catalog) Rankings(ctx context.Context, category string, page int) (models.Ranking, error) {
	var lastErr error
	for _, p := range c.providers {
		r, ok := p.(Rankinger)
		if !ok {
			continue
		}
		out, err := r.Rankings(ctx, category, page)
		if err == nil && len(out.Items) > 0 {
			return out, nil
		}
		if err != nil {
			lastErr = err
		}
	}
	if lastErr != nil {
		return models.Ranking{}, lastErr
	}
	return models.Ranking{Category: category}, nil
}

// HotSearches returns the first provider that publishes trending words.
func (c *Catalog) HotSearches(ctx context.Context) ([]string, error) {
	var lastErr error
	for _, p := range c.providers {
		t, ok := p.(Trendinger)
		if !ok {
			continue
		}
		words, err := t.HotSearches(ctx)
		if err == nil && len(words) > 0 {
			return words, nil
		}
		if err != nil {
			lastErr = err
		}
	}
	if lastErr != nil {
		return nil, lastErr
	}
	return nil, nil
}

// Seasons groups a series' episodes by season number, in ascending order.
func (c *Catalog) Seasons(ctx context.Context, id string) ([]models.Season, error) {
	episodes, err := c.Episodes(ctx, id)
	if err != nil {
		return nil, err
	}
	byNumber := map[int][]models.Episode{}
	var numbers []int
	for _, e := range episodes {
		if _, seen := byNumber[e.Season]; !seen {
			numbers = append(numbers, e.Season)
		}
		byNumber[e.Season] = append(byNumber[e.Season], e)
	}
	sort.Ints(numbers)
	seasons := make([]models.Season, 0, len(numbers))
	for _, n := range numbers {
		eps := byNumber[n]
		sort.Slice(eps, func(i, j int) bool { return eps[i].Number < eps[j].Number })
		seasons = append(seasons, models.Season{Number: n, Episodes: eps})
	}
	return seasons, nil
}

// Stream returns the first provider that resolves id.
func (c *Catalog) Stream(ctx context.Context, id string, season, episode int) (models.Stream, error) {
	return c.first(func(p provider.Provider) (models.Stream, error) {
		return p.Stream(ctx, id, season, episode)
	})
}

// Subtitles returns the first provider that resolves id for one episode.
func (c *Catalog) Subtitles(ctx context.Context, id string, season, episode int) ([]models.Subtitle, error) {
	return c.first(func(p provider.Provider) ([]models.Subtitle, error) { return p.Subtitles(ctx, id, season, episode) })
}

// Play composes a subject's stream renditions and subtitle tracks. Streams are
// required; subtitles are best-effort, so a title that has none still plays.
func (c *Catalog) Play(ctx context.Context, id string, season, episode int) (models.PlayInfo, error) {
	stream, err := c.Stream(ctx, id, season, episode)
	if err != nil {
		return models.PlayInfo{}, err
	}
	info := models.PlayInfo{Streams: renditions(stream), Subtitles: []models.SubtitleTrack{}}
	if subs, err := c.Subtitles(ctx, id, season, episode); err == nil {
		for _, s := range subs {
			info.Subtitles = append(info.Subtitles, models.SubtitleTrack{
				Language: s.Lang, URL: s.URL, Format: s.Format,
			})
		}
	}
	return info, nil
}

// Suggestions returns type-ahead terms for a query from the first provider that
// answers, falling back to the query's own search titles.
func (c *Catalog) Suggestions(ctx context.Context, q string) ([]string, error) {
	terms, err := c.first(func(p provider.Provider) ([]string, error) { return p.Suggest(ctx, q) })
	if err == nil && len(terms) > 0 {
		return terms, nil
	}
	items, serr := c.Search(ctx, q)
	if serr != nil {
		if err != nil {
			return nil, err
		}
		return nil, serr
	}
	titles := make([]string, 0, len(items))
	for _, s := range items {
		if s.Title != "" {
			titles = append(titles, s.Title)
		}
	}
	return titles, nil
}

// renditions flattens a stream's qualities, falling back to the bare URL. The
// per-rendition cookie is the media request's only credential (see
// player-spec.md §8), so it must not be dropped here, and the stream kind
// (media vs. web embed) must survive the flatten: a web embed never reaches a
// native player or downloader.
func renditions(s models.Stream) []models.StreamRendition {
	out := make([]models.StreamRendition, 0, len(s.Qualities))
	for _, q := range s.Qualities {
		kind := q.Kind
		if kind == "" {
			kind = s.Kind
		}
		out = append(out, models.StreamRendition{Quality: q.Label, URL: q.URL, Size: q.Size, Cookie: q.Cookie, Kind: kind})
	}
	if len(out) == 0 && s.URL != "" {
		out = append(out, models.StreamRendition{Quality: "Auto", URL: s.URL, Cookie: s.Headers["Cookie"], Kind: s.Kind})
	}
	return out
}

// first tries each provider in order, returning the first success.
func (c *Catalog) first[T any](fn func(provider.Provider) (T, error)) (T, error) {
	var zero T
	var lastErr error
	for _, p := range c.providers {
		v, err := fn(p)
		if err == nil {
			return v, nil
		}
		lastErr = err
	}
	return zero, lastErr
}
