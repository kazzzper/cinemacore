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
	if gate.Size != "120.0 MB" {
		t.Errorf("Size = %q, want 120.0 MB", gate.Size)
	}
	if gate.Bytes != 125850401 {
		t.Errorf("Bytes = %d, want 125850401", gate.Bytes)
	}
}

func TestSizeLabel_FallbackToHumanSize(t *testing.T) {
	page := `<span class="statd">size</span><span>1.5 GB</span>`
	gate, err := ParseGate(`<form name="F1"><input name="op" value="download2"><input name="id" value="x"></form>` + page)
	if err != nil {
		t.Fatalf("ParseGate: %v", err)
	}
	if gate.Size != "1.5 GB" {
		t.Fatalf("Size = %q", gate.Size)
	}
	want := int64(1.5 * 1024 * 1024 * 1024)
	if gate.Bytes != want {
		t.Fatalf("Bytes = %d, want %d", gate.Bytes, want)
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
		GateSize   string            `json:"gate_size"`
		GateBytes  int64             `json:"gate_bytes"`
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
	if gate.Size != v.GateSize {
		t.Errorf("Size = %q, want %q", gate.Size, v.GateSize)
	}
	if gate.Bytes != v.GateBytes {
		t.Errorf("Bytes = %d, want %d", gate.Bytes, v.GateBytes)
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
