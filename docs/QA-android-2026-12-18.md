# Android QA report — Cinemacore on API 36 (Pixel 6 AVD)

**Build:** debug APK from HEAD `7a7f450` (working tree), `com.cinemacore.app`
**Device:** AVD `Cinemacore_API36`, Android 16 (API 36), x86_64, KVM, Pixel 6 profile
**Default viewport:** 1080×2400 @ 420 dpi (411 dp wide)
**Compact viewports tested:** 720×1280 @ 320 dpi (360 dp) and 640×1136 @ 320 dpi (320 dp)
**Method:** adb-driven taps, `uiautomator dump` for bounds, screenshots for every state.
**Evidence:** `/tmp/opencode/qa/` (`<name>.png` screenshot, `<name>.xml` a11y tree, `<name>.txt` visible text) plus the loose `/tmp/opencode/*.png` captures named in the findings.

> Caveat: the emulator runs on the host GPU (Intel HD 620 / llvmpipe) with 4 vCPUs.
> Performance numbers are a signal, not a phone measurement; confirm jank on a real device.

---

## 1. Summary

| # | Severity | Area | Finding |
|---|----------|------|---------|
| 1 | **P1** | Onboarding | The **Skip** button is drawn under the status bar and cannot be tapped |
| 2 | **P1** | Downloads | **No play-while-downloading entry** on Android, and the progressive path cannot engage for segmented downloads |
| 3 | **P2** | Navigation | Bottom nav is cluttered at 320 dp: **"Downloads" wraps to two lines** |
| 4 | **P2** | Player | Playback options sheet shows **raw byte counts** as quality sizes |
| 5 | **P2** | Player | Quality radio is **out of sync** with the stream actually playing |
| 6 | **P2** | Home | Home **stutters**; gfxinfo: 27.5 % janky frames (needs device confirmation) |
| 7 | **P3** | Search | Suggestion pills are **clipped at the right edge** at 320 dp (LazyRow with no edge padding) |
| 8 | **P3** | Detail | Metadata chip row can run off-screen (last chip cut mid-word) |
| 9 | **P3** | Loading | "Taking longer than usual. Check your connection." appears while the request is still running and later succeeds |
| 10 | **P3** | Onboarding | The default "MovieBox Normal" card is not exposed as a clickable node in the a11y tree |

Positive notes are in §3.

---

## 2. Findings


### 2.1 [P1] Onboarding Skip is under the status bar and untappable

**Observed.** On the first onboarding page the "Skip" label sits in the status-bar strip at
the top-right, beside the Wi-Fi/battery icons.

**Evidence.**
- `qa-01-skip-tap.png`, `qa-02-skip-tap2.png` — screen unchanged after tapping Skip.
- `screen3.png` — Skip drawn next to the battery icon.
- a11y bounds from `uiautomator dump`:
  - Skip clickable parent: `[907,22][1059,148]`
  - Status bar inset: `[0,0][1080,128]`; mandatory system-gesture inset: `[0,0][1080,160]`
- Taps at `(983,85)` and `(983,140)` did nothing; a tap on **Continue** advanced the page, so
  input works and only Skip is blocked.

**Suspected cause.** The onboarding top bar does not consume `WindowInsets.statusBars`
(edge-to-edge draw). Skip's 148 px bottom edge is inside the 160 px gesture inset.

**Suggested fix.** Apply status-bar insets to the onboarding header (e.g.
`Modifier.windowInsetsPadding(WindowInsets.statusBars)` or `statusBarsPadding()`), keeping
Skip below y = 128 px. Verify with a tap in the emulator.

**Acceptance.** Skip is fully visible below the status bar and a tap on it reaches the last
onboarding page; Continue still works.

---

### 2.2 [P1] No play-while-downloading entry, and the progressive path cannot engage

**Observed.** An in-progress episode has no Play affordance anywhere in Downloads, and the
internal progressive path is effectively unreachable.

**Evidence / code.**
- `DownloadsScreen.kt:692` and `DownloadShowScreen.kt:349` gate Play on
  `item.isFinished` / `DownloadStatus.COMPLETED`; in-progress rows only expose pause/remove.
- `PlayerViewModel.kt:1009` only tries the growing file when the player is opened for that
  episode, via `inProgressCopy` (`:1186`), which requires `status == DOWNLOADING` **and**
  `ProgressivePlayback.isReady(partFile)`.
- `DownloadEngine.kt:352-354` plans multiple segments (`SegmentPlanner`); `:456-515`
  downloads them as `<file>.segN` and only concatenates them into `.part` after **all**
  segments finish (`:514-515`); `:578` defines `partFile`.
- Live check: while `4631758689819579160-s1e3-480p` was DOWNLOADING at 25 MB,
  `files/downloads/` contained only `.seg0…seg9` and **no `.part`** → `isReady()` is false →
  progressive playback never starts.
- Trying to open the episode in the player while downloading fell back to the network copy
  (quality label 1080p, buffering at 0:00).

**Suggested fix (choose one, product decision).**
1. Add a Play action for in-progress rows when metadata is committed, and make the engine
   drain completed segments into `.part` in order while downloading, so
   `ProgressivePlayback.isReady` can turn true; **or**
2. Keep the current entryless behaviour but document it in the UI ("Plays when the download
   finishes") and remove the now-dead progressive plumbing.

**Acceptance.** Either a downloading episode is playable from its prefix (with a resume
point and a network fallback when the prefix stalls), or the UI states the limitation and
no unreachable code remains.

---

### 2.3 [P2] Bottom navigation is cluttered at 320 dp

**Observed.** At 320 dp the "Downloads" label wraps to "Download / s"; items are cramped and
the selected pill (Search/Settings) is wider than the icon-only neighbours.

**Evidence.** `small320-home2.png`, `small320-search-pills.png`, `small320-home.png`.

**Cause.** `AppRoot.kt:294-313` uses a plain `NavigationBar` + `NavigationBarItem` with
`label = { Text(stringResource(tab.labelRes)) }`; Material3 wraps the label by default.

**Suggested fix.** One-line labels (`maxLines = 1`, `softWrap = false`,
`overflow = TextOverflow.Ellipsis`), a smaller label style at compact widths, reduced
horizontal item padding, or icon-only items below ~360 dp. Shortening the string to
"Saved" is a product option but changes terminology.

**Acceptance.** At 320 dp every label is one line, no clipping, and each tab is ≥ 48 dp
touch target.

---

### 2.4 [P2] Player quality rows show raw byte counts

**Observed.** Playback options → Quality lists `1080p 247835359`, `720p 157785533`,
`480p 95320177`.

**Evidence.** `player-options5.png` (sheet open), `player-options4.png`.

**Cause.** `StreamRendition.size` is a byte string shown verbatim; Android already has
`PlaybackPolicy.formatSize(bytes)`.

**Suggested fix.** Format the size ("247.8 MB") or hide it, and keep the label the primary
line.

**Acceptance.** No bare integer is ever shown as a size in the player sheet.

---

### 2.5 [P2] Quality radio is out of sync with the playing stream

**Observed.** While the downloaded **480p** file for S1E2 played, the sheet marked
**1080p** selected.

**Evidence.** `player-options5.png`; `files/downloads/…-s1e2-480p.mp4` is the file that was
opened.

**Suspected cause.** For local playback `state.rendition` is null, and the sheet falls back
to the first entry of `state.streams` (the network ladder, hydrated later).

**Suggested fix.** When playing a local/progressive file, mark the entry matching the
download's quality (or none), never the first network rung.

**Acceptance.** The selected radio always matches the bytes being played, or nothing is
selected for local files.

---

### 2.6 [P2] Home stutters

**Reported by the user.** Scrolling Home is visibly janky.

**Evidence.** `dumpsys gfxinfo com.cinemacore.app` after scrolling Home:
```
Total frames rendered: 2905
Janky frames: 798 (27.47%)   (legacy 45.99%)
50th 16ms · 90th 32ms · 95th 65ms · 99th 250ms
Slow UI thread: 215 · Slow issue draw commands: 699 · Missed vsync: 123
```
**Suspected causes.** Large hero artwork decoded at full size, frequent recomposition of
the hero pager / rails, and image loading without downsampling.

**Suggested fix.** Downsample artwork to the view size, stabilise lambdas/keys in the hero
and rails, use `derivedStateOf` for paging state, and measure again with
`dumpsys gfxinfo` before/after.

**Acceptance.** On the same AVD the janky-frame share drops materially (e.g. < 10 %) with
no visual change. Re-measure on a real device before closing.

---

### 2.7 [P3] Suggestion pills clip at the right edge at 320 dp

**Observed.** At 320 dp the second pill ("Inception: Jump Right Into the Action") runs to
the screen edge with no margin; the first pill is partly under the floating IME toolbar
(that toolbar is an emulator artifact, not the app).

**Evidence.** `small320-search-pills.png`, `small360-search-pills3.png`.

**Note.** `SearchScreen.kt:393` renders suggestions in a `LazyRow`, so it scrolls; this is
an affordance/polish issue, not a functional break.

**Suggested fix.** Add end content padding to the LazyRow and cap pill width (ellipsis) so
the next pill peeks instead of bleeding off-screen.

---

### 2.8 [P3] Metadata chip row can run off-screen on Detail

**Observed.** On the Inception detail the chips read `2010 · 2h 28m · Action · Adventure ·
Sci-Fi · Original A…` with the last chip cut mid-word at the right edge.

**Evidence.** `qa-detail3.png`.

**Suggested fix.** Confirm the row is horizontally scrollable; if it is not, make it a
`LazyRow` (or wrap) and never cut a chip mid-label.

---

### 2.9 [P3] "Taking longer than usual" while the request still succeeds

**Observed.** Home and Search showed the slow-connection state with Try again, while the
original request was still in flight; content appeared seconds later without a retry.

**Evidence.** `qa-06-home-wait.png`, `small360-home5.png` sequence.

**Suggested fix.** Keep the retry affordance but distinguish "still loading (slow)" from
"failed" (spinner + message rather than an error tone), or cancel the request when the
message is shown so Try again is the only path forward.

---

### 2.10 [P3] Onboarding catalogue card is not in the a11y clickable tree

**Observed.** On the catalogue chooser the "MovieBox Normal" card has no clickable node,
while the "Stream Hype Web" card does (`[63,667][1017,940]`).

**Evidence.** `qa-04-page3.png` + its a11y dump.

**Suggested fix.** Render both cards as selectable controls (`selectable`/`Role.RadioButton`)
even when one is pre-selected, so TalkBack and tests can see the choice.

---

## 3. What looked right

- Player (landscape) plays a completed download, renders captions, and its chrome fits:
  `player-01.png`, `player-02.png`, `player-controls.png`.
- Downloads show screen lists per-episode state, size and progress; a failed item shows a
  banner on the list ("1 download failed — retry it from its row") with retry/remove icons:
  `downloads-list.png`, `downloads-show.png`.
- Download quality sheet is clear and human-readable ("93.5 MB · MP4")
  (`qa-blackish-quality2.png`) — contrast with §2.4.
- Settings and all four sub-screens render at 360 dp: `settings-ott`,
  `settings-stremio`, `settings-source`, `settings-playback`.
- Live TV country list loads and scrolls at 360 dp (`live-360.png`).
- Detail at 360 dp wraps the title cleanly and keeps Play/Download side by side
  (`small360-detail.png`).

---

## 4. Environment notes

- Notifications permission dialog appears on first launch; dismissing it is required before
  the nav responds (`settings2.png`).
- The floating microphone/search/emoji toolbar on the left of Search screenshots is the
  emulator IME, not the app.
- OTT Hub is empty for the MovieBox source by design ("No streaming services are available
  for this source").
- The provider currently answers most titles with the anti-piracy decoy, so playback of
  catalogue streams is not a reliable QA target right now; completed downloads are.

---

## 5. Suggested order for an agent

1. §2.1 Skip/status bar (small, self-contained).
2. §2.4 + §2.5 player sheet (small, testable).
3. §2.3 navbar at 320 dp (small, visual).
4. §2.2 play-while-downloading (needs a product decision; the largest).
5. §2.6 Home jank (measure-first).
6. §2.7–§2.10 polish.

Do not remove the existing progressive plumbing in `PlayerViewModel` /
`GrowingFileDataSource` while fixing §2.2; it is used for the in-progress path once a
`.part` exists.
