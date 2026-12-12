# Plan — Subtitle delay, drift correction and language-locked captions

Status: **proposal only, no code.** Written 2026-12-12 after vetting the caption path on both
devices.
Scope: `mobile/ios/CinemacoreCore`, `mobile/ios/Cinemacore`, `mobile/android/app`,
`contracts/`, `docs/PARITY.md`.

Read alongside [`PARITY.md`](PARITY.md), [`DESIGN.md`](DESIGN.md) and
[`PLAN-gateway-feature-expansion.md`](PLAN-gateway-feature-expansion.md) (same
evidence-first format).

---

## 0. Problem

Captions are loadable and selectable on both platforms, but the viewer has **no way to move them
in time** and **no way to ask for more of the language they want**. Three user-visible
consequences:

1. Provider captions for a re-encode are often a few tenths of a second early or late, and
   nothing in the player can nudge them.
2. Community captions are matched to a *specific release*; the wrong release drifts progressively
   (23.976 vs 25 fps is ~4%, roughly 2.4 minutes per hour). A constant offset cannot fix that,
   which is why the app already tells viewers to go pick another file
   (`PlayerOptionsSheet.swift:281`).
3. The language preference that the community lookup already honours is **unreachable**: nothing
   in either app writes it, and the lookup is a one-shot capped at ten results, so "more Hindi
   subtitles" cannot be expressed.

## 1. What exists today (vet, 2026-12-12)

| Concern | iOS | Android |
|---|---|---|
| Provider captions | `get-ext-captions` keyed by `resourceId`; the playing episode's id comes from the resource listing (`core/provider/moviebox/recovery.go`, `MovieBoxRepository.swift:504`) | Same endpoint, same per-episode keying (`DirectMovieBoxRepository.kt`) |
| Community captions | `FreeSubtitles`: Cinemeta → OpenSubtitles v3, keyless, `limit: 10`, ranked *preferred language → English → rest*, release label kept | Identical port (`FreeSubtitles.kt`), same limit and ranking |
| Normalisation | SRT → WebVTT (`SubtitleConverter`) and cached on disk (`SubtitleCache`) | SRT → WebVTT (`SubtitleCache.toVtt`), cached, rejects bodies without `-->` |
| **Cue rendering** | **App-owned.** `SubtitleDocument` (`SubtitleCues.swift`) binary-searches cues; `addPeriodicTimeObserver` at 0.25 s (`PlayerModel.swift:1122`) drives `activeCue`; SwiftUI `captionOverlay` draws it (`PlayerScreen.swift:476`) — 6-line cap, 62% scrim, hit-testing off | **ExoPlayer-owned.** The track is attached as `MediaItem.SubtitleConfiguration` (`PlayerViewModel.kt:1041`) and `PlayerView` draws it (`PlayerActivity.kt:64`). Position is polled at 500 ms for chrome only (`PROGRESS_POLL_MS`) |
| Offset / sync | none | none, and Media3 exposes no API to shift a mounted track |
| Language preference | `LibrarySettings.preferredLanguage` (`LibraryStore.swift:41`), read by the community lookup | `AppSettings.preferredLanguage` (`AppSettings.kt:98`), same |
| Downloads | captions archived as `.vtt` beside the media and replayed through the same picker (`DownloadedSubtitle`) | same (`SubtitleCache.store`) |

### Findings that shape the plan

1. **iOS already has the seam.** Cue selection is a pure function of the playhead, so a delay is
   one arithmetic step. Android has no equivalent: the cue's on-screen moment lives inside
   ExoPlayer.
2. **`preferredLanguage` is dead weight.** Both apps read it; **no settings screen writes it**.
3. **Drift is already acknowledged in copy** but not in code.
4. **Rebuilding the media source is not a viable control loop.** `reprepare()` preserves the
   position, but re-prepare re-buffers the stream — so "nudge until it lines up" on Android cannot
   be implemented as a VTT rewrite plus `setMediaSource`.

## 2. Design

### 2.1 Timing model

One record, applied at render time (files on disk are never rewritten, so downloads and offline
playback inherit the correction):

```swift
struct SubtitleTiming: Codable, Hashable {
    var offset: Double   // seconds; positive = captions later
    var rate: Double     // 1.0 = no drift; 0.96 = captions run 4% slow
}
```

Mapping from media position `m` to subtitle time `s`:

```
s = (m − offset) / rate
```

`+` delay moves captions later; `rate < 1` makes a slow track catch up. Both are identity at
`(0, 1)`.

### 2.2 Persistence

- iOS: `LibrarySettings.subtitleTiming: [String: SubtitleTiming]`, decoded with
  `decodeIfPresent` and defaulting to empty.
- Android: `AppSettings.subtitleTiming: Map<String, SubtitleTiming>`, default empty.
- Key: `subjectID|language|provider` (`provider` ∈ `provider`, `community`, `downloaded`).
  Series-wide on purpose — a correction that vanishes on the next episode is the complaint this
  feature exists to remove.
- Values are clamped (`|offset| ≤ 30 s`, `0.90 ≤ rate ≤ 1.10`) on read and write, so a corrupted
  document cannot make captions disappear.

### 2.3 Calibration (drift)

Every manual adjustment records `(position, cumulativeDelay)`. Once two adjustments are at least
60 s apart, the player offers **"Correct drift"**:

```
rate   = 1 − (delay2 − delay1) / (position2 − position1)
offset = position1 − (position1 − delay1) · rate
```

The second nudge *is* the second calibration point; there is no separate wizard and no stopwatch.
The computed rate is clipped to `[0.90, 1.10]` and the action is undoable.

### 2.4 UI

- Subtitles tab of the player sheet: a `Sync` row — `−` / `+` in 0.1 s steps with a live label
  (`−1.2 s`), `Reset`, and the drift suggestion once it is available.
- Settings → Subtitles: **Language** (writes `preferredLanguage`, today unsettable) and
  **Lock subtitles to language** (default off).
- Picker: an "only my language" filter chip and a `More in <Language>` action when the community
  list is truncated at the limit.

## 3. Phases

| Phase | Work | Acceptance |
|---|---|---|
| **P0** | Port `SubtitleDocument` to Kotlin; stop attaching subtitles to `MediaItem`; render a Compose caption overlay; add a 250 ms cue tick while a track is selected; keep the iOS visual spec (6 lines, same scrim, bottom-anchored, not hit-testable) | Same cue visible at the same playhead on both platforms for the same VTT; no double captions; cue boundary behaviour matches `SubtitleCuesTests` (start inclusive, end exclusive, gap ⇒ nil); device check that PiP is not worse than today |
| **P1** | `SubtitleTiming` + `s = (m − offset)/rate` + `Sync` row + persistence on both platforms | Offset applies to provider, community and downloaded tracks; survives an episode switch and an app restart; `−1.2 s` on iOS and Android shows the same cue; negative time yields no cue |
| **P2** | Calibration: two-point rate, `Correct drift`, undo, clamping | A synthetic 4% drift track is corrected to under 0.2 s at one hour; a single adjustment produces no rate suggestion; undo restores `(0, 1)` |
| **P3** | Settings → Subtitles language + lock; `More in <Language>`; picker filter | Lock selects that language on the next episode across all three sources and never silently falls back to another language; `More` appends past the limit without duplicates (existing `SubtitleTracks.merging`) |

Order: **P0 → P1 → P3 → P2**. P3 is independent and cheap; P2 only becomes reachable after a
viewer has adjusted twice, so it can trail.

## 4. Parity and tests

- New shared vectors: `contracts/subtitle-timing-vectors.json` — `(position, offset, rate, cues)`
  → expected cue text, asserted by the Swift and Kotlin suites the way
  `contracts/signing-vectors.json` pins signing.
- Unit coverage: transform maths, clamping, persistence round-trip, key derivation, cue boundary
  cases, drift calibration (including the "points too close together" rejection).
- `docs/PARITY.md` rows: **Subtitle delay**, **Drift correction**, **Language lock**, **More in
  language** — one row each, `✅` only when both platforms land.
- No wire change: provider captions are unchanged and community lookups are client-side HTTPS, so
  `contracts/openapi.yaml` and the generated clients stay untouched.

## 5. Risks

| Risk | Mitigation |
|---|---|
| Taking over Android rendering loses Media3's caption styling | One overlay component with the same visual spec as iOS; verify on device against the current look |
| PiP: overlays may not render in the PiP window | Verify first; if today's PiP shows captions, disable the Sync row in PiP rather than regress it. Do not block P0 on this — decide with evidence |
| A wrong `rate` is worse than a wrong `offset` | Clip to `[0.90, 1.10]`, require two points ≥ 60 s apart, and always show the value plus Undo |
| Series-wide key can carry a bad offset to a different release | The key includes the source; switching tracks re-reads the key for that track. Per-episode overrides are the open question below |
| `preferredLanguage` gains meaning it did not have | It is already read that way by the community lookup on both platforms; the setting only makes existing behaviour reachable |

## 6. Rejected options

| Option | Why not |
|---|---|
| Rewrite the VTT with shifted timestamps and re-prepare the media on Android | `setMediaSource`/`reprepare` re-buffers the stream, so each 0.1 s nudge stutters — unusable as a calibration loop |
| Custom Media3 `SubtitleDecoderFactory` that shifts cues at decode time | Decoded cues are held in buffers; an offset change would still need a re-prepare, and the path is far less testable than a pure parser |
| Bake the offset into archived download captions | A viewing preference would become destructive: fixing one episode would corrupt the archive, and switching offset would need a re-download |
| Auto-detect drift from container vs caption duration | Unreliable across releases and would silently mis-correct; a manual two-point fix is honest and recoverable |
| A second caption provider behind an API key | The key cannot ship in a binary; the current keyless source is the constraint we live with |

## 7. Open questions

1. Did "keep getting more subtitles based on the language" also mean consulting a second keyed
   provider, or only expanding the current keyless lookup filtered to the locked language?
2. Series-wide offset only, or an explicit "this episode only" override as well?
3. If Android PiP shows captions today, is losing them in exchange for full sync control
   acceptable?
4. Should `More in <Language>` re-query the network each time, or cache the full addon response
   per episode and page locally?
