// Package downloadwella parses the DownloadWella gate pages: the form a
// browser POSTs to get a direct link, and the page that carries that link.
// The direct link is deliberately never followed here: it is bound to the
// requesting device's IP and expires, so only the device resolves it.
package downloadwella

import (
	"fmt"
	"html"
	"net"
	"regexp"
	"strings"
)

// Gate is the form the download page serves to a normal browser. The fields
// are the ones the page itself posts; no ad script or timer is bypassed.
type Gate struct {
	Action string
	Fields map[string]string
}

var (
	formRe  = regexp.MustCompile(`(?is)<form[^>]*\bname=["']F1["'][^>]*>`)
	inputRe = regexp.MustCompile(`(?is)<input\b[^>]*>`)
	attrRe  = regexp.MustCompile(`(?i)([a-z-]+)\s*=\s*"([^"]*)"`)
	linkRe  = regexp.MustCompile(`(?is)<a\b[^>]*\bhref\s*=\s*"([^"]+)"[^>]*>`)
)

// ParseGate extracts the download form from a gate page. It returns an error
// when the page has no download form, so a changed page is reported instead of
// posted as an empty request.
func ParseGate(page string) (Gate, error) {
	form := formRe.FindString(page)
	if form == "" {
		return Gate{}, fmt.Errorf("downloadwella: gate form not found")
	}
	gate := Gate{Fields: map[string]string{}}
	gate.Action = html.UnescapeString(strings.TrimSpace(attr(form, "action")))
	start := strings.Index(page, form)
	rest := page[start+len(form):]
	if end := strings.Index(strings.ToLower(rest), "</form>"); end >= 0 {
		rest = rest[:end]
	}
	for _, tag := range inputRe.FindAllString(rest, -1) {
		name := strings.TrimSpace(attr(tag, "name"))
		if name == "" {
			continue
		}
		gate.Fields[name] = html.UnescapeString(attr(tag, "value"))
	}
	if gate.Fields["op"] == "" || gate.Fields["id"] == "" {
		return Gate{}, fmt.Errorf("downloadwella: gate form missing op or id")
	}
	return gate, nil
}

// ParseDirectLink extracts the direct file URL from the page the gate answers
// with. Only the download subdomain path shape is accepted.
func ParseDirectLink(page string) (string, error) {
	for _, m := range linkRe.FindAllStringSubmatch(page, -1) {
		raw := html.UnescapeString(m[1])
		if isDirect(raw) {
			return raw, nil
		}
	}
	return "", fmt.Errorf("downloadwella: direct link not found")
}

func isDirect(raw string) bool {
	rest, ok := strings.CutPrefix(raw, "https://")
	if !ok {
		return false
	}
	host, path, ok := strings.Cut(rest, "/")
	if !ok {
		return false
	}
	hostOnly := host
	if h, _, err := net.SplitHostPort(host); err == nil {
		hostOnly = h
	}
	if !strings.HasSuffix(hostOnly, ".downloadwella.com") && !strings.HasSuffix(hostOnly, ".wetafiles.com") {
		return false
	}
	return strings.HasPrefix(path, "d/")
}

// attr reads one attribute value from a tag, case-insensitively.
func attr(tag, name string) string {
	for _, m := range attrRe.FindAllStringSubmatch(tag, -1) {
		if strings.EqualFold(m[1], name) {
			return m[2]
		}
	}
	return ""
}
