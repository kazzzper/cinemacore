package moviebox

import (
	"errors"
	"fmt"
	"net/http"
	"strings"

	"github.com/solo12345689/cinemacore/core/session"
)

// ErrRegionLocked is the sentinel for a provider refusal that names the
// region. It is distinct from UnavailableError: retrying cannot fix it and the
// viewer is offered a region change instead.
var ErrRegionLocked = errors.New("moviebox: title is not available in this region")

// RegionLockedError carries the region the request was made for.
type RegionLockedError struct {
	Region string
	Status int
}

func (e *RegionLockedError) Error() string {
	region := e.Region
	if region == "" {
		region = "this region"
	}
	return fmt.Sprintf("moviebox: not available in %s", region)
}

func (e *RegionLockedError) Unwrap() error { return ErrRegionLocked }

// RegionLocked lets the HTTP layer classify the refusal without importing this
// provider package.
func (e *RegionLockedError) RegionLocked() bool { return true }

// LockedRegion returns the region the refusal names.
func (e *RegionLockedError) LockedRegion() string { return e.Region }

// IsRegionLocked reports whether err is or wraps a region refusal.
func IsRegionLocked(err error) bool {
	return errors.Is(err, ErrRegionLocked)
}

// ClassifyLockout turns an explicit provider refusal into a RegionLockedError.
// Only a real 403/451 or a gateway message that names a region/licence refusal
// qualifies; the anti-piracy decoy is a code-0 success and never reaches here.
func ClassifyLockout(status int, message, region string) error {
	if status == http.StatusForbidden || status == http.StatusUnavailableForLegalReasons {
		return &RegionLockedError{Region: region, Status: status}
	}
	m := strings.ToLower(message)
	if strings.Contains(m, "not available in your region") ||
		strings.Contains(m, "not available in this region") ||
		strings.Contains(m, "region not supported") ||
		strings.Contains(m, "geo-restricted") ||
		strings.Contains(m, "licen") {
		return &RegionLockedError{Region: region, Status: status}
	}
	return nil
}

// classifyError inspects a session failure and returns a region refusal when
// the gateway explicitly said so. Everything else is returned unchanged.
func classifyError(err error, region string) error {
	if err == nil {
		return nil
	}
	if code := session.StatusOf(err); code != 0 {
		if lock := ClassifyLockout(code, err.Error(), region); lock != nil {
			return lock
		}
	}
	if lock := ClassifyLockout(0, err.Error(), region); lock != nil {
		return lock
	}
	return err
}
