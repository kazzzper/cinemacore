// Package resources finds downloadable files for a title through opt-in
// detectors. A detector returns the download page a device resolves later;
// it never returns a direct file link, because that link is bound to the
// requesting device and expires.
package resources

import (
	"context"
	"log/slog"

	"github.com/solo12345689/cinemacore/core/models"
)

// Request is what a detector needs to find files for one title or episode.
type Request struct {
	Title   string
	Year    int
	Season  int
	Episode int
	Kind    string
}

// Detector is one source of downloadable files. An empty result is a normal
// answer; an error means the source could not be read.
type Detector interface {
	ID() string
	Find(ctx context.Context, req Request) ([]models.ResourceDetector, error)
}

// Registry runs every enabled detector and merges their results.
type Registry struct {
	detectors []Detector
	log       *slog.Logger
}

// NewRegistry builds a registry over the enabled detectors.
func NewRegistry(log *slog.Logger, ds ...Detector) *Registry {
	return &Registry{detectors: ds, log: log}
}

// Len reports how many detectors are enabled.
func (r *Registry) Len() int {
	if r == nil {
		return 0
	}
	return len(r.detectors)
}

// Find runs all detectors. A failing detector is logged and skipped; the call
// fails only when every detector fails, because a missing source is not an
// answer about the title.
func (r *Registry) Find(ctx context.Context, req Request) ([]models.ResourceDetector, error) {
	if r == nil || len(r.detectors) == 0 {
		return []models.ResourceDetector{}, nil
	}
	seen := make(map[string]struct{})
	out := make([]models.ResourceDetector, 0)
	var firstErr error
	failures := 0
	for _, d := range r.detectors {
		items, err := d.Find(ctx, req)
		if err != nil {
			failures++
			if firstErr == nil {
				firstErr = err
			}
			if r.log != nil {
				r.log.Warn("resource detector failed", "detector", d.ID(), "err", err)
			}
			continue
		}
		for _, it := range items {
			if it.ResourceID == "" {
				continue
			}
			if _, dup := seen[it.ResourceID]; dup {
				continue
			}
			seen[it.ResourceID] = struct{}{}
			out = append(out, it)
		}
	}
	if len(out) == 0 && failures == len(r.detectors) && firstErr != nil {
		return nil, firstErr
	}
	return out, nil
}
