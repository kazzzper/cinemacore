# Architecture

## Shape

```
core/ (Go, pure)  ──►  server/ (HTTP)   ──►  remote clients (iOS, Android, TUI)
```

**Dependency rule (CI-enforced):** `core/` imports nothing from `server/`, `mobile/`, or `tools/`. Everything flows inward to `core/`.

Clients that use the gateway reach the core over HTTP. Android's default built-in source instead
signs and calls MovieBox directly from the device (`mobile/android/app/src/main/java/com/cinemacore/app/data/direct/`);
the gateway remains a separately selectable source. When no source answers, the resolver installs
an unavailable catalog and the app shows the offline state with a Go to Downloads action; there is
no bundled demo catalog.

There is deliberately **no `gobind`/embedded-core path**: the iOS app signs natively in Swift
(`mobile/ios/CinemacoreCore/Sources/CinemacoreCore/Signing.swift`), so no cgo or
macOS toolchain is required and the algorithm has exactly one implementation per language, pinned by
`contracts/signing-vectors.json`. See `adr/0002`.

## Packages

| Package | Responsibility |
|---|---|
| `core/sign` | Gateway signing: `X-Client-Token`, `x-tr-signature`, `X-Gslb-Sign`. Frozen by golden vectors. |
| `core/session` | Signed HTTP client: host failover, guest token, GET response cache. |
| `core/provider` | `Provider` interface + adapters (`moviebox`, `streamhype`; later `bdix`, `addons`, `tv`). |
| `core/catalog` | Aggregation over providers: merge/dedupe search, fall through on failure. |
| `core/store/cache` | LRU + TTL cache. |
| `core/store/library` | Watchlist, history, resume position. *(planned — T-005)* |
| `core/fetch` | Segmented download with range resume, media proxy. *(planned — T-005)* |
| `server` | HTTP transport only: routing, JSON, error envelope. |
| `cmd/cinemacore` | Wiring, config, graceful shutdown. |

## Signing

All gateway requests are signed in `core/sign`. The contract was implemented independently in the Python reference (`moviebox_api/utils.py`) and the Rust TUI (`crypto.rs`) and both agree; the Go port is pinned to golden vectors generated from the Python reference (`core/sign/sign_test.go`). Never change signing without a new vector and a versioned decision.

## Connectivity ladder (clients)

1. Direct signed request to the remote server (default for the gateway path).
2. Loopback HTTP proxy (swift-nio on iOS, Kotlin on Android) only when 1 cannot work.

Android's default is the built-in MovieBox source: it signs and calls MovieBox directly from the
device, with no gateway and no loopback proxy. A six-second probe falls back to the labelled demo
catalog when it fails or times out.

Media and subtitle requests are **not** routed through either: the CDN expects only a `User-Agent` and
the per-rendition `Cookie`, so they are fetched directly with header fields. The loopback proxy exists
for signing-sensitive API flows, not for playback.

## Stream kinds

A rendition is not always media. `StreamRendition.kind` (and the `Stream` it came from) carries how the
URL plays: empty means direct media an `AVPlayer` can open, `web` means a browser-rendered embed page.
`core/catalog` preserves the marker through the stream → `PlayInfo` flattening because it is the only
thing that stops an embed page from being handed to the media stack or queued as a download. The
`streamhype` adapter is the source that emits it (`adr/0007`); MovieBox never does.

## Further reading

- Consolidated plan: `plan.md`
- Rules: `../rules/`
- Work board: `../tasks/`
