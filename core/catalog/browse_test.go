package catalog

import (
	"context"
	"testing"

	"github.com/solo12345689/cinemacore/core/models"
)

type extrasProvider struct {
	discovery []models.Subject
	without   bool
}

func (e extrasProvider) Name() string { return "extras" }
func (e extrasProvider) Home(context.Context) (models.Page, error) {
	return models.Page{Sections: []models.Section{{Title: "Trending", Items: []models.Subject{
		{ID: "1", Title: "Alpha", Year: 2025, Genres: []string{"Action"}, Cast: []models.CastMember{{Name: "Ada", Role: "Lead", Avatar: "https://cdn.invalid/ada.jpg"}}},
		{ID: "2", Title: "Beta", Year: 2021, Genres: []string{"Drama"}},
	}}}}, nil
}
func (e extrasProvider) Search(context.Context, string) ([]models.Subject, error) { return nil, nil }
func (e extrasProvider) Detail(context.Context, string) (models.Subject, error) {
	return models.Subject{}, nil
}
func (e extrasProvider) Episodes(context.Context, string) ([]models.Episode, error) { return nil, nil }
func (e extrasProvider) Stream(context.Context, string, int, int) (models.Stream, error) {
	return models.Stream{}, nil
}
func (e extrasProvider) Subtitles(context.Context, string, int, int) ([]models.Subtitle, error) {
	return nil, nil
}
func (e extrasProvider) Suggest(context.Context, string) ([]string, error) { return nil, nil }
func (e extrasProvider) Discovery(context.Context) ([]models.Subject, error) {
	return e.discovery, nil
}
func (e extrasProvider) SearchSubtitles(context.Context, string) ([]models.CaptionHit, error) {
	return []models.CaptionHit{{Lang: "en", Name: "English", URL: "https://cdn.invalid/en.vtt"}}, nil
}
func (e extrasProvider) Filters(context.Context, int) ([]models.FilterGroup, error) {
	return []models.FilterGroup{{Key: "genre", Title: "Genre", Values: []string{"All", "Action", "Drama"}}}, nil
}

type plainProvider struct{ extrasProvider }

func (plainProvider) Name() string { return "plain" }
func (plainProvider) Home(context.Context) (models.Page, error) {
	return models.Page{Sections: []models.Section{{Title: "Only", Items: []models.Subject{{ID: "9", Title: "Plain"}}}}}, nil
}

func TestDiscoveryWithoutCapabilityIsEmptyNotError(t *testing.T) {
	items, err := New(plainProvider{}).Discovery(context.Background())
	if err != nil || len(items) != 0 {
		t.Fatalf("Discovery = %v, %v; want empty nil", items, err)
	}
}

func TestDiscoveryAndCaptionSearchFromCapability(t *testing.T) {
	c := New(extrasProvider{discovery: []models.Subject{{ID: "d1", Title: "Curated"}}})
	items, err := c.Discovery(context.Background())
	if err != nil || len(items) != 1 || items[0].ID != "d1" {
		t.Fatalf("Discovery = %+v, %v", items, err)
	}
	hits, err := c.SearchSubtitles(context.Background(), "avatar")
	if err != nil || len(hits) != 1 || hits[0].Lang != "en" {
		t.Fatalf("SearchSubtitles = %+v, %v", hits, err)
	}
	groups, err := c.Filters(context.Background(), 1)
	if err != nil || len(groups) != 1 || groups[0].Key != "genre" {
		t.Fatalf("Filters = %+v, %v", groups, err)
	}
}

func TestBrowseNarrowsAndSkipsUnmappedValues(t *testing.T) {
	c := New(extrasProvider{})
	items, err := c.Browse(context.Background(), models.FilterSelection{Genre: "Action"})
	if err != nil || len(items) != 1 || items[0].ID != "1" {
		t.Fatalf("genre browse = %+v, %v", items, err)
	}
	items, err = c.Browse(context.Background(), models.FilterSelection{Year: "2021"})
	if err != nil || len(items) != 1 || items[0].ID != "2" {
		t.Fatalf("year browse = %+v, %v", items, err)
	}
	items, err = c.Browse(context.Background(), models.FilterSelection{Year: "2020s"})
	if err != nil || len(items) != 2 {
		t.Fatalf("decade browse = %+v, %v", items, err)
	}
	items, err = c.Browse(context.Background(), models.FilterSelection{Year: "1990s"})
	if err != nil || len(items) != 0 {
		t.Fatalf("empty decade browse = %+v, %v", items, err)
	}
	// An unmapped chip value yields no matches instead of failing the request.
	items, err = c.Browse(context.Background(), models.FilterSelection{Genre: "NotAGenre"})
	if err != nil || len(items) != 0 {
		t.Fatalf("unmapped browse = %+v, %v", items, err)
	}
}

func TestPersonCollectsCastCredits(t *testing.T) {
	c := New(extrasProvider{discovery: []models.Subject{
		{ID: "3", Title: "Gamma", Cast: []models.CastMember{{Name: "Ada", Role: "Guest"}}},
	}})
	p, err := c.Person(context.Background(), "Ada")
	if err != nil {
		t.Fatalf("Person: %v", err)
	}
	if p.Name != "Ada" || p.Avatar == "" || len(p.Titles) != 2 {
		t.Fatalf("person = %+v", p)
	}
	if p.Titles[0].Title != "Alpha" || p.Titles[1].Title != "Gamma" {
		t.Fatalf("titles = %+v", p.Titles)
	}
}
