package session

import (
	"crypto/md5"
	"encoding/hex"
)

// ClientBuild is the value of the `X-Client-Build` header:
//
//	stamp + "." + md5(certSHA256 + "oneroom" + stamp)
//
// The header is only useful when both inputs are the reference client's real
// values; an empty input means the header is not sent at all rather than sent
// with a guess. The formula is deterministic and covered by a test, but the
// stamp and certificate it needs are still unknown, so nothing depends on the
// header being present today.
func ClientBuild(stamp, certSHA256 string) string {
	if stamp == "" || certSHA256 == "" {
		return ""
	}
	sum := md5.Sum([]byte(certSHA256 + "oneroom" + stamp))
	return stamp + "." + hex.EncodeToString(sum[:])
}
