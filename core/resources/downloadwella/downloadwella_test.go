package downloadwella

import (
	"encoding/json"
	"os"
	"strings"
	"testing"
)

func TestParseGate_FormFields(t *testing.T) {
	b, err := os.ReadFile("testdata/gate.html")
	if err != nil {
		t.Fatal(err)
	}
	gate, err := ParseGate(string(b))
	if err != nil {
		t.Fatalf("ParseGate: %v", err)
	}
	if gate.Action != "" {
		t.Errorf("Action = %q, want empty (posts to the same page)", gate.Action)
	}
	for _, key := range []string{"op", "id", "rand", "referer", "method_free", "method_premium"} {
		if _, ok := gate.Fields[key]; !ok {
			t.Errorf("missing field %q", key)
		}
	}
	if gate.Fields["op"] != "download2" || gate.Fields["id"] != "REDACTEDCODE" {
		t.Errorf("unexpected fields: %#v", gate.Fields)
	}
}

func TestParseGate_MissingForm_Errors(t *testing.T) {
	if _, err := ParseGate("<html><body>no form</body></html>"); err == nil {
		t.Fatal("expected an error for a page without the gate form")
	}
}

func TestParseDirectLink_Anchor(t *testing.T) {
	b, err := os.ReadFile("testdata/direct.html")
	if err != nil {
		t.Fatal(err)
	}
	got, err := ParseDirectLink(string(b))
	if err != nil {
		t.Fatalf("ParseDirectLink: %v", err)
	}
	want := "https://dwbe01.downloadwella.com/d/REDACTEDTOKEN/The.Cat.In.The.Hat.(THENKIRI.COM).2026.WEBRip.DOWNLOADED.FROM.THENKIRI.COM.mkv"
	if got != want {
		t.Errorf("got %q, want %q", got, want)
	}
}

func TestParseDirectLink_WetafilesWithPort(t *testing.T) {
	page := `<a href="https://nkweta1.wetafiles.com:443/d/token/Stranger.Things.S04E01.mkv">dl</a>`
	got, err := ParseDirectLink(page)
	if err != nil {
		t.Fatalf("ParseDirectLink: %v", err)
	}
	if !strings.Contains(got, "wetafiles.com:443/d/token/") {
		t.Fatalf("got %q", got)
	}
}

func TestSharedVectors_MatchGoParser(t *testing.T) {
	b, err := os.ReadFile("../../../contracts/resource-gate-vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	var v struct {
		GateHTML   string            `json:"gate_html"`
		GateFields map[string]string `json:"gate_fields"`
		DirectHTML string            `json:"direct_html"`
		DirectURL  string            `json:"direct_url"`
	}
	if err := json.Unmarshal(b, &v); err != nil {
		t.Fatal(err)
	}
	gate, err := ParseGate(v.GateHTML)
	if err != nil {
		t.Fatalf("ParseGate: %v", err)
	}
	for k, want := range v.GateFields {
		if got := gate.Fields[k]; got != want {
			t.Errorf("field %s = %q, want %q", k, got, want)
		}
	}
	got, err := ParseDirectLink(v.DirectHTML)
	if err != nil {
		t.Fatalf("ParseDirectLink: %v", err)
	}
	if got != v.DirectURL {
		t.Errorf("direct url = %q, want %q", got, v.DirectURL)
	}
}

func TestParseDirectLink_RejectsOtherHosts(t *testing.T) {
	page := `<a href="https://downloadwella.com/other/page.html">x</a>`
	if _, err := ParseDirectLink(page); err == nil {
		t.Fatal("expected an error for a non-direct link")
	}
}
