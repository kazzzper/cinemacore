package session

import (
	"encoding/json"
	"fmt"
	"regexp"
	"strings"
)

// Region is one validated provider identity region. Header, X-Client-Info and
// timezone all come from this one value so they cannot drift apart.
type Region struct {
	Code     string
	Timezone string
}

var isoRegion = regexp.MustCompile(`^[A-Z]{2}$`)

var regionTimezones = map[string]string{
	"IN": "Asia/Kolkata",
	"US": "America/New_York",
	"GB": "Europe/London",
	"CA": "America/Toronto",
	"AU": "Australia/Sydney",
	"AE": "Asia/Dubai",
	"SA": "Asia/Riyadh",
	"NG": "Africa/Lagos",
	"BR": "America/Sao_Paulo",
	"MX": "America/Mexico_City",
	"DE": "Europe/Berlin",
	"FR": "Europe/Paris",
	"ES": "Europe/Madrid",
	"IT": "Europe/Rome",
	"JP": "Asia/Tokyo",
	"KR": "Asia/Seoul",
	"SG": "Asia/Singapore",
	"MY": "Asia/Kuala_Lumpur",
	"PH": "Asia/Manila",
	"ID": "Asia/Jakarta",
	"PK": "Asia/Karachi",
	"BD": "Asia/Dhaka",
	"TR": "Europe/Istanbul",
	"ZA": "Africa/Johannesburg",
	"KE": "Africa/Nairobi",
	"EG": "Africa/Cairo",
}

// ResolveRegion validates a two-letter region code and returns its timezone.
// An empty code falls back to the historical default IN; anything else that is
// not ISO-3166 alpha-2 is rejected before it can reach the wire.
func ResolveRegion(code string) (Region, error) {
	code = strings.ToUpper(strings.TrimSpace(code))
	if code == "" {
		code = "IN"
	}
	if !isoRegion.MatchString(code) {
		return Region{}, fmt.Errorf("session: region %q is not a two-letter country code", code)
	}
	tz := regionTimezones[code]
	if tz == "" {
		// A valid code without a curated zone still gets a consistent UTC
		// entry rather than leaving the old region's timezone in place.
		tz = "UTC"
	}
	return Region{Code: code, Timezone: tz}, nil
}

// WithRegion rewrites the region and timezone fields of an existing
// X-Client-Info JSON document. Other fields are preserved; an unparseable
// document is returned unchanged with an error.
func WithRegion(clientInfo, region string) (string, error) {
	r, err := ResolveRegion(region)
	if err != nil {
		return clientInfo, err
	}
	info := map[string]any{}
	if clientInfo != "" {
		if err := json.Unmarshal([]byte(clientInfo), &info); err != nil {
			return clientInfo, fmt.Errorf("session: decode client info: %w", err)
		}
	}
	info["region"] = r.Code
	info["timezone"] = r.Timezone
	b, err := json.Marshal(info)
	if err != nil {
		return clientInfo, err
	}
	return string(b), nil
}
