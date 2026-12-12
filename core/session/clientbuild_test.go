package session

import "testing"

func TestClientBuild(t *testing.T) {
	// md5("certoneroom133") = 2a90d7172a62161f320b978ad33e49ce
	// A fixed vector, so a refactor cannot change the header silently.
	if got, want := ClientBuild("133", "cert"), "133.2a90d7172a62161f320b978ad33e49ce"; got != want {
		t.Fatalf("ClientBuild(133, cert) = %q, want %q", got, want)
	}
}

func TestClientBuildNeedsBothInputs(t *testing.T) {
	if got := ClientBuild("", "cert"); got != "" {
		t.Errorf("missing stamp = %q, want empty", got)
	}
	if got := ClientBuild("133", ""); got != "" {
		t.Errorf("missing certificate = %q, want empty", got)
	}
}
