package catalog

import (
	"context"
	"sort"
	"strings"

	"github.com/solo12345689/cinemacore/core/models"
)

// Discoverer is implemented by providers that publish a curated list.
type Discoverer interface {
	Discovery(ctx context.Context) ([]models.Subject, error)
}

// CaptionSearcher is implemented by providers that can search captions by text.
type CaptionSearcher interface {
	SearchSubtitles(ctx context.Context, q string) ([]models.CaptionHit, error)
}

// Filterer is implemented by providers that publish a filter schema.
type Filterer interface {
	Filters(ctx context.Context, subjectType int) ([]models.FilterGroup, error)
}

// Discovery returns the first provider's curated list. A provider without the
// capability yields an empty list and no error, so the home rail just hides.
func (c *Catalog) Discovery(ctx context.Context) ([]models.Subject, error) {
	var lastErr error
	for _, p := range c.providers {
		d, ok := p.(Discoverer)
		if !ok {
			continue
		}
		items, err := d.Discovery(ctx)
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

// SearchSubtitles queries each provider that supports caption search and
// returns the first non-empty answer.
func (c *Catalog) SearchSubtitles(ctx context.Context, q string) ([]models.CaptionHit, error) {
	var lastErr error
	for _, p := range c.providers {
		s, ok := p.(CaptionSearcher)
		if !ok {
			continue
		}
		hits, err := s.SearchSubtitles(ctx, q)
		if err == nil && len(hits) > 0 {
			return hits, nil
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

// Filters returns the first provider's filter schema.
func (c *Catalog) Filters(ctx context.Context, subjectType int) ([]models.FilterGroup, error) {
	var lastErr error
	for _, p := range c.providers {
		f, ok := p.(Filterer)
		if !ok {
			continue
		}
		groups, err := f.Filters(ctx, subjectType)
		if err == nil && len(groups) > 0 {
			return groups, nil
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

// Browse narrows the loaded catalogue by a genre/year chip pair. It is a
// client-side filter over the provider's home rails so an unmapped chip value
// is skipped instead of failing the request. An empty selection returns the
// whole catalogue.
func (c *Catalog) Browse(ctx context.Context, sel models.FilterSelection) ([]models.Subject, error) {
	genre := strings.ToLower(strings.TrimSpace(sel.Genre))
	year := strings.TrimSpace(sel.Year)
	if genre == "all" {
		genre = ""
	}
	if strings.EqualFold(year, "all") {
		year = ""
	}
	var out []models.Subject
	seen := map[string]bool{}
	add := func(items []models.Subject) {
		for _, s := range items {
			if s.ID == "" || seen[s.ID] || !matchesSelection(s, genre, year) {
				continue
			}
			seen[s.ID] = true
			out = append(out, s)
		}
	}
	if page, err := c.Home(ctx); err == nil {
		for _, sec := range page.Sections {
			add(sec.Items)
		}
	}
	if disc, err := c.Discovery(ctx); err == nil {
		add(disc)
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].Title < out[j].Title })
	return out, nil
}

// matchesSelection reports whether a subject matches the mapped values. An
// unrecognised value (not present on the subject) simply yields no match; the
// caller skips it rather than failing.
func matchesSelection(s models.Subject, genre, year string) bool {
	if genre != "" {
		ok := false
		for _, g := range s.Genres {
			if strings.EqualFold(strings.TrimSpace(g), genre) {
				ok = true
				break
			}
		}
		if !ok {
			return false
		}
	}
	if year != "" {
		if strings.HasSuffix(year, "s") {
			start, err := parseInt(year[:len(year)-1])
			if err != nil || s.Year < start || s.Year >= start+10 {
				return false
			}
		} else {
			want, err := parseInt(year)
			if err != nil || s.Year != want {
				return false
			}
		}
	}
	return true
}

func parseInt(s string) (int, error) {
	n := 0
	if s == "" {
		return 0, errNotNumber
	}
	for _, r := range s {
		if r < '0' || r > '9' {
			return 0, errNotNumber
		}
		n = n*10 + int(r-'0')
	}
	return n, nil
}

type regionErr string

func (e regionErr) Error() string { return string(e) }

const errNotNumber = regionErr("not a number")

// Person returns the cast member's credits among the loaded titles. Cast taps
// open this page even when no rail carries the person's name.
func (c *Catalog) Person(ctx context.Context, name string) (models.Person, error) {
	name = strings.TrimSpace(name)
	person := models.Person{Name: name, Titles: []models.Subject{}}
	if name == "" {
		return person, nil
	}
	seen := map[string]bool{}
	collect := func(items []models.Subject) {
		for _, s := range items {
			if s.ID == "" || seen[s.ID] {
				continue
			}
			for _, member := range s.Cast {
				if !strings.EqualFold(strings.TrimSpace(member.Name), name) {
					continue
				}
				seen[s.ID] = true
				person.Titles = append(person.Titles, s)
				if person.Avatar == "" {
					person.Avatar = member.Avatar
				}
				if person.Role == "" {
					person.Role = member.Role
				}
				break
			}
		}
	}
	if page, err := c.Home(ctx); err == nil {
		for _, sec := range page.Sections {
			collect(sec.Items)
		}
	}
	if disc, err := c.Discovery(ctx); err == nil {
		collect(disc)
	}
	sort.SliceStable(person.Titles, func(i, j int) bool { return person.Titles[i].Title < person.Titles[j].Title })
	return person, nil
}
