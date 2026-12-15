package session

import "errors"

// StatusError preserves the HTTP status behind a gateway failure so a provider
// can classify an explicit refusal (403/451 region lock-out) instead of
// treating every failed rung as "no source". The message stays identical to
// the previous error string.
type StatusError struct {
	Status int
	Method string
	Path   string
	Err    error
}

func (e *StatusError) Error() string {
	if e.Err != nil {
		return e.Err.Error()
	}
	return "session: request failed"
}

func (e *StatusError) Unwrap() error { return e.Err }

// StatusOf extracts the HTTP status from err, or zero when err is not a
// StatusError.
func StatusOf(err error) int {
	var se *StatusError
	if errors.As(err, &se) {
		return se.Status
	}
	return 0
}
