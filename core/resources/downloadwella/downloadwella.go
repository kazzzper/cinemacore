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
	"strconv"
	"strings"
)

// Gate is the form the download page serves to a normal browser. The fields
// are the ones the page itself posts; no ad script or timer is bypassed.
type Gate struct {
	Action string
	Fields map[string]string
	// Size is the human-readable label beside the gate form, e.g. "120.0 MB".
	Size string
	// Bytes is the exact size from the forum-code block, or the rounded label
	// converted when the exact count is absent.
	Bytes int64
}

var (
	formRe      = regexp.MustCompile(`(?is)<form[^>]*\bname=["']F1["'][^>]*>`)
	inputRe     = regexp.MustCompile(`(?is)<input\b[^>]*>`)
	attrRe      = regexp.MustCompile(`(?i)([a-z-]+)\s*=\s*"([^"]*)"`)
	linkRe      = regexp.MustCompile(`(?is)<a\b[^>]*\bhref\s*=\s*"([^"]+)"[^>]*>`)
	sizeLabelRe = regexp.MustCompile(`(?is)<span\b[^>]*\bclass=["'][^"']*\bstatd\b[^"']*["'][^>]*>\s*size\s*</span>\s*<span\b[^>]*>([^<]+)</span>`)
	sizeBytesRe = regexp.MustCompile(`(?i)-\s*(\d+)\s*\[/URL\]`)
	humanSizeRe = regexp.MustCompile(`(?i)^([0-9]+(?:\.[0-9]+)?)\s*(B|KB|MB|GB|TB)$`)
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
	gate.Size = sizeLabel(page)
	gate.Bytes = fileBytes(page)
	return gate, nil
}

// sizeLabel reads the size shown beside the gate form, if the page has one.
func sizeLabel(page string) string {
	m := sizeLabelRe.FindStringSubmatch(page)
	if m == nil {
		return ""
	}
	return strings.TrimSpace(html.UnescapeString(m[1]))
}

// fileBytes reads the exact byte count from the forum-code block, falling back
// to the rounded size label when only that is present.
func fileBytes(page string) int64 {
	if m := sizeBytesRe.FindStringSubmatch(page); m != nil {
		if n, err := strconv.ParseInt(m[1], 10, 64); err == nil && n > 0 {
			return n
		}
	}
	label := sizeLabel(page)
	if label == "" {
		return 0
	}
	m := humanSizeRe.FindStringSubmatch(label)
	if m == nil {
		return 0
	}
	value, err := strconv.ParseFloat(m[1], 64)
	if err != nil || value <= 0 {
		return 0
	}
	power := map[string]int{"B": 0, "KB": 1, "MB": 2, "GB": 3, "TB": 4}[strings.ToUpper(m[2])]
	for i := 0; i < power; i++ {
		value *= 1024
	}
	return int64(value)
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
