package resources

import (
	"context"
	"errors"
	"testing"

	"github.com/solo12345689/cinemacore/core/models"
)

type stubDetector struct {
	id    string
	items []models.ResourceDetector
	err   error
}

func (s stubDetector) ID() string { return s.id }
func (s stubDetector) Find(context.Context, Request) ([]models.ResourceDetector, error) {
	return s.items, s.err
}

func TestRegistryFind_MergesAndDedupes(t *testing.T) {
	a := stubDetector{id: "a", items: []models.ResourceDetector{{ResourceID: "x", Name: "one"}}}
	b := stubDetector{id: "b", items: []models.ResourceDetector{{ResourceID: "x", Name: "dup"}, {ResourceID: "y", Name: "two"}}}
	got, err := NewRegistry(nil, a, b).Find(context.Background(), Request{Title: "t"})
	if err != nil {
		t.Fatal(err)
	}
	if len(got) != 2 {
		t.Fatalf("got %d items, want 2", len(got))
	}
}

func TestRegistryFind_FailingDetectorSkipped(t *testing.T) {
	bad := stubDetector{id: "bad", err: errors.New("down")}
	good := stubDetector{id: "good", items: []models.ResourceDetector{{ResourceID: "x", Name: "one"}}}
	got, err := NewRegistry(nil, bad, good).Find(context.Background(), Request{Title: "t"})
	if err != nil {
		t.Fatalf("Find: %v", err)
	}
	if len(got) != 1 {
		t.Fatalf("got %d items, want 1", len(got))
	}
}

func TestRegistryFind_AllFail_Error(t *testing.T) {
	bad := stubDetector{id: "bad", err: errors.New("down")}
	if _, err := NewRegistry(nil, bad).Find(context.Background(), Request{Title: "t"}); err == nil {
		t.Fatal("expected an error when every detector fails")
	}
}

func TestRegistryFind_EmptyIsNotError(t *testing.T) {
	got, err := NewRegistry(nil, stubDetector{id: "a"}).Find(context.Background(), Request{Title: "t"})
	if err != nil {
		t.Fatal(err)
	}
	if got == nil || len(got) != 0 {
		t.Fatalf("want non-nil empty list, got %#v", got)
	}
}
