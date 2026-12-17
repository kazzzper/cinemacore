package main

import (
	"encoding/json"
	"regexp"
	"testing"

	"github.com/solo12345689/cinemacore/core/session"
)

// The gateway answers 406 "find no content" on content endpoints (search,
// detail, play-info) for IMEI-shaped 15-digit device ids; it wants the 32-hex
// Android id shape the live clients send.
func TestClientInfoDeviceIDIsAndroidID(t *testing.T) {
	var info map[string]any
	region, _ := session.ResolveRegion("IN")
	if err := json.Unmarshal([]byte(clientInfo(region)), &info); err != nil {
		t.Fatalf("clientInfo() is not JSON: %v", err)
	}
	id, _ := info["device_id"].(string)
	if !regexp.MustCompile(`^[0-9a-f]{32}$`).MatchString(id) {
		t.Errorf("device_id = %q; want 32 lowercase hex", id)
	}
}
