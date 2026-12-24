// Command cinemacore runs the REST API: the source-of-truth catalog and the
// provider gateway (MovieBox, StreamHype or both, per CINEMACORE_PROVIDER).
package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"github.com/solo12345689/cinemacore/core/catalog"
	"github.com/solo12345689/cinemacore/core/provider"
	"github.com/solo12345689/cinemacore/core/provider/moviebox"
	"github.com/solo12345689/cinemacore/core/provider/streamhype"
	"github.com/solo12345689/cinemacore/core/resources"
	"github.com/solo12345689/cinemacore/core/resources/thenkiri"
	"github.com/solo12345689/cinemacore/core/session"
	"github.com/solo12345689/cinemacore/server"
)

const version = "0.1.0"

// defaultHosts is the gateway pool in failover order. One deployment filters an
// identity that its siblings accept, so a single host is a single point of
// failure rather than a default.
var defaultHosts = []string{
	"api6.aoneroom.com",
	"api6sg.aoneroom.com",
	"api5.aoneroom.com",
	"api4.aoneroom.com",
	"api4sg.aoneroom.com",
	"api.aoneroom.com",
	"api.inmoviebox.com",
	"apig.inmoviebox.com",
}

func main() {
	log := slog.New(slog.NewTextHandler(os.Stderr, &slog.HandlerOptions{Level: slog.LevelInfo}))

	mbClient := newMovieboxClient(log)
	providers, err := buildProviders(log, mbClient)
	if err != nil {
		log.Error("provider configuration failed", "err", err)
		os.Exit(1)
	}

	resRegistry, err := buildResources(log)
	if err != nil {
		log.Error("resource configuration failed", "err", err)
		os.Exit(1)
	}

	srv := server.New(server.Options{
		Catalog:   catalog.New(providers...),
		Version:   version,
		SpecPath:  envOr("CINEMACORE_SPEC", "contracts/openapi.yaml"),
		Logger:    log,
		Session:   mbClient,
		Resources: resRegistry,
	})

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	errCh := make(chan error, 1)
	go func() { errCh <- srv.ListenAndServe(envOr("CINEMACORE_ADDR", ":8080")) }()

	select {
	case <-ctx.Done():
		log.Info("shutdown signal received")
	case err := <-errCh:
		if err != nil && !errors.Is(err, context.Canceled) {
			log.Error("server error", "err", err)
			os.Exit(1)
		}
	}
	time.Sleep(50 * time.Millisecond)
}

// buildProviders resolves CINEMACORE_PROVIDER (moviebox | streamhype | all)
// into the catalog's provider list. moviebox stays the default, so the
// deployed gateway does not change shape unintentionally; "all" merges search
// across both and falls through detail/stream in list order.
func buildProviders(log *slog.Logger, mbClient *session.Client) ([]provider.Provider, error) {
	switch envOr("CINEMACORE_PROVIDER", "moviebox") {
	case "streamhype":
		key := os.Getenv("TMDB_API_KEY")
		if key == "" {
			return nil, fmt.Errorf("CINEMACORE_PROVIDER=streamhype requires TMDB_API_KEY")
		}
		log.Info("catalog source: streamhype (TMDB + web embeds)")
		return []provider.Provider{streamhype.New(key)}, nil
	case "all":
		list := []provider.Provider{moviebox.New(mbClient)}
		if key := os.Getenv("TMDB_API_KEY"); key != "" {
			log.Info("catalog source: moviebox + streamhype")
			list = append(list, streamhype.New(key))
		} else {
			log.Warn("catalog source: moviebox only (TMDB_API_KEY unset, streamhype disabled)")
		}
		return list, nil
	case "moviebox":
		log.Info("catalog source: moviebox")
		return []provider.Provider{moviebox.New(mbClient)}, nil
	default:
		return nil, fmt.Errorf("unknown CINEMACORE_PROVIDER %q: want moviebox, streamhype or all", os.Getenv("CINEMACORE_PROVIDER"))
	}
}

// buildResources resolves CINEMACORE_RESOURCES (comma-separated detector
// names; empty = off). When off no detector exists, so the route is not
// mounted and no upstream request is ever made.
func buildResources(log *slog.Logger) (*resources.Registry, error) {
	raw := strings.TrimSpace(os.Getenv("CINEMACORE_RESOURCES"))
	if raw == "" {
		return nil, nil
	}
	list := make([]resources.Detector, 0)
	for _, part := range strings.Split(raw, ",") {
		token := strings.TrimSpace(part)
		if token == "" {
			continue
		}
		switch token {
		case thenkiri.ID:
			list = append(list, thenkiri.New(&http.Client{Timeout: 8 * time.Second}))
		default:
			return nil, fmt.Errorf("unknown CINEMACORE_RESOURCES %q: want thenkiri", token)
		}
	}
	if len(list) == 0 {
		return nil, nil
	}
	ids := make([]string, 0, len(list))
	for _, d := range list {
		ids = append(ids, d.ID())
	}
	log.Info("resource detectors enabled", "detectors", strings.Join(ids, ","))
	return resources.NewRegistry(log, list...), nil
}

// newMovieboxClient boots the signed session client and warms the guest
// session in the background; the gateway may be unreachable, so it must not
// block startup.
func newMovieboxClient(log *slog.Logger) *session.Client {
	region := identityRegion(log)
	client := session.New(session.Config{
		Hosts:      hostList(),
		Region:     region.Code,
		ClientInfo: clientInfo(region),
		// Only sent once the reference stamp and certificate are configured;
		// a guessed header is worse than no header.
		ClientBuild: session.ClientBuild(
			envOr("CINEMACORE_CLIENT_BUILD_STAMP", "50020126"),
			os.Getenv("CINEMACORE_CLIENT_BUILD_CERT"),
		),
	})
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if err := client.Guest(ctx); err != nil {
			log.Warn("guest session unavailable; continuing unauthenticated", "err", err)
			return
		}
		log.Info("guest session acquired")
	}()
	return client
}

// hostList reads the gateway host pool; CINEMACORE_HOSTS overrides.
func hostList() []string {
	if h := os.Getenv("CINEMACORE_HOSTS"); h != "" {
		var hosts []string
		if json.Unmarshal([]byte(h), &hosts) == nil && len(hosts) > 0 {
			return hosts
		}
	}
	return defaultHosts
}

// clientInfo mirrors the official app's device metadata envelope. The gateway
// filters on it, so the fields (and the region/MCC pair) matter. `device_id`
// must be a 32-hex Android id: content endpoints (search, detail, play-info)
// answer 406 "find no content" for the IMEI-shaped 15-digit id used before.
func identityRegion(log *slog.Logger) session.Region {
	r, err := session.ResolveRegion(os.Getenv("CINEMACORE_REGION"))
	if err != nil {
		log.Warn("invalid CINEMACORE_REGION; using IN", "err", err)
		r, _ = session.ResolveRegion("IN")
	}
	return r
}

func clientInfo(region session.Region) string {
	info := map[string]any{
		"package_name":    "com.community.oneroom",
		"version_name":    "4.0.02",
		"version_code":    50020126,
		"os":              "android",
		"os_version":      "14",
		"install_ch":      "ps",
		"device_id":       deviceID(),
		"install_store":   "ps",
		"gaid":            "",
		"brand":           "Google",
		"model":           "Pixel 6",
		"system_language": "en",
		"net":             "wifi",
		"region":          region.Code,
		"timezone":        region.Timezone,
		"sp_code":         "404",
	}
	b, _ := json.Marshal(info)
	return string(b)
}

// deviceID is one 32-hex Android id per install, written once and reused.
//
// A shared constant made every gateway client look like the same device, and
// the provider answers 406 for an identity it has filtered. The value is not a
// secret, so a plain file next to the user's config is enough; a failure to
// write it still yields a valid id for this process.
func deviceID() string {
	path := filepath.Join(stateDir(), "device_id")
	if b, err := os.ReadFile(path); err == nil {
		if id := strings.TrimSpace(string(b)); isDeviceID(id) {
			return id
		}
	}
	id := newDeviceID()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err == nil {
		_ = os.WriteFile(path, []byte(id+"\n"), 0o644)
	}
	return id
}

func stateDir() string {
	if dir := os.Getenv("CINEMACORE_STATE_DIR"); dir != "" {
		return dir
	}
	if dir, err := os.UserConfigDir(); err == nil {
		return filepath.Join(dir, "cinemacore")
	}
	return "cinemacore"
}

func isDeviceID(id string) bool {
	if len(id) != 32 {
		return false
	}
	for _, r := range id {
		if (r < '0' || r > '9') && (r < 'a' || r > 'f') {
			return false
		}
	}
	return true
}

// newDeviceID draws 16 random bytes and hex-encodes them: 32 lowercase hex, the
// shape the gateway accepts.
func newDeviceID() string {
	b := make([]byte, 16)
	if _, err := rand.Read(b); err != nil {
		// A device id must exist even when the entropy source fails; collisions
		// here are a worse outcome than a predictable one.
		for i := range b {
			b[i] = byte(time.Now().UnixNano() >> (i % 8 * 8))
		}
	}
	return hex.EncodeToString(b)
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
