package session

import (
	"encoding/json"
	"testing"
)

func TestResolveRegionDefaultsAndValidation(t *testing.T) {
	r, err := ResolveRegion("")
	if err != nil || r.Code != "IN" || r.Timezone != "Asia/Kolkata" {
		t.Fatalf("default region = %+v, %v", r, err)
	}
	r, err = ResolveRegion("us")
	if err != nil || r.Code != "US" || r.Timezone != "America/New_York" {
		t.Fatalf("lower-case region = %+v, %v", r, err)
	}
	if _, err := ResolveRegion("USA"); err == nil {
		t.Fatal("three-letter region accepted")
	}
	if _, err := ResolveRegion("1A"); err == nil {
		t.Fatal("non-letter region accepted")
	}
}

func TestWithRegionKeepsHeaderAndClientInfoConsistent(t *testing.T) {
	ci, err := WithRegion(`{"region":"IN","timezone":"Asia/Kolkata","device_id":"x"}`, "GB")
	if err != nil {
		t.Fatalf("WithRegion: %v", err)
	}
	var out map[string]any
	if err := json.Unmarshal([]byte(ci), &out); err != nil {
		t.Fatalf("decode: %v", err)
	}
	if out["region"] != "GB" || out["timezone"] != "Europe/London" || out["device_id"] != "x" {
		t.Fatalf("client info = %+v", out)
	}
}
