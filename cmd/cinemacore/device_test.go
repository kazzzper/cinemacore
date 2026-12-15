package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDeviceIDPersistsPerInstall(t *testing.T) {
	t.Setenv("CINEMACORE_STATE_DIR", t.TempDir())
	t.Setenv("HOME", t.TempDir())

	first := deviceID()
	if !isDeviceID(first) {
		t.Fatalf("deviceID() = %q; want 32 lowercase hex", first)
	}
	if second := deviceID(); second != first {
		t.Fatalf("second call = %q; want the first value %q", second, first)
	}
	if _, err := os.Stat(filepath.Join(os.Getenv("CINEMACORE_STATE_DIR"), "device_id")); err != nil {
		t.Fatalf("device id was not written: %v", err)
	}
}

func TestDeviceIDRejectsACorruptFile(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("CINEMACORE_STATE_DIR", dir)
	if err := os.WriteFile(filepath.Join(dir, "device_id"), []byte("not-a-device-id\n"), 0o644); err != nil {
		t.Fatal(err)
	}

	id := deviceID()
	if !isDeviceID(id) {
		t.Fatalf("deviceID() = %q after a corrupt file; want 32 lowercase hex", id)
	}
}

func TestIsDeviceID(t *testing.T) {
	cases := map[string]bool{
		"aabbccddeeff00112233445566778899":  true,
		"AABBCCDDEEFF00112233445566778899":  false,
		"aabbccddeeff0011223344556677889":   false,
		"aabbccddeeff00112233445566778899c": false,
		"":                                  false,
	}
	for value, want := range cases {
		if got := isDeviceID(value); got != want {
			t.Errorf("isDeviceID(%q) = %v, want %v", value, got, want)
		}
	}
}
