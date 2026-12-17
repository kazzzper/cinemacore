# 0008 — Playback v2 shadow spike gate (Add-on A)

- Status: accepted — **gate failed, add-on deleted**
- Date: 2026-12-15
- Scope: `core/addons/playbackv2`, server route, contract tag, flag

## Context

`play-info/v2` and `resource/v2` were proposed as a possible second recovery rung.
The rule in `PLAN-gateway-feature-expansion.md` §5.1 was:

> Adopt only if v2 yields additional playable streams or resolutions where v1 returns a
> single copy, **and** never regresses the decoy path. Otherwise delete the add-on and
> record why.

A shadow add-on was implemented (`CINEMACORE_ADDONS=playback-v2` mounted a diagnostic
route that compared v1 and v2 counts and resolution labels without changing any
response; it never logged URLs). The gate run then compared v1 and v2 live.

## Measurement (2026-12-15, live, region IN, 32-hex device id)

All nine subjects from the live `daily-movie-rec` discovery page were compared with
`play-info` vs `play-info/v2` (`se=0&ep=0`, as the app opens a movie):

| Subject | v1 streams / resolutions | v2 streams / resolutions | Extra? |
|---|---|---|---|
| 9125263522157447264 | 2 / 360, 480 | 2 / 360, 480 | no |
| 4550735679579380296 | 0 / — | 0 / — | no |
| 6362380029225487048 | 3 / 360, 480, 1080 | 3 / 360, 480, 1080 | no |
| 8800426770374744992 | 3 / 360, 480, 1080 | 3 / 360, 480, 1080 | no |
| 8548014991247562192 | 0 / — | 0 / — | no |
| 277269076836241096 | 0 / — | 0 / — | no |
| 3594709590157448016 | 3 / 360, 480, 1080 | 3 / 360, 480, 1080 | no |
| 5919710793842541680 | 3 / 360, 480, 1080 | 3 / 360, 480, 1080 | no |
| 317614306860908496 | 2 / 360, 480 | 2 / 360, 480 | no |

A series check (`subjectId=6345442372864823416&se=1&ep=1`) returned 0 streams on both.
Separately, `resource/v2` answered HTTP 404 for the probes tried (`page`/`perPage` and
`epFrom`/`epTo`), so its `collectionResolutions`/`position` fields never arrived either.

**Result: v2 yielded zero extra streams and zero extra resolutions where v1 answered,
and did not turn any empty v1 answer into a playable v2 answer.**

## Decision

1. The gate **fails**. Do not append v2 to the recovery ladder.
2. Delete the add-on: `core/addons/playbackv2`, its server route
   `GET /v1/addons/playback-v2/shadow`, its contract tag/endpoint/schema, its flag
   token and its tests were removed in the same change. `CINEMACORE_ADDONS` retains
   only the Live TV add-on.
3. The decoy path is unchanged and still returns "no playable source".

## Consequences

- No v2 code remains to maintain; the catalog path keeps the single v1 ladder.
- If `resource/v2` later answers with a stable parameter contract, re-run a fresh
  shadow spike before writing any adapter code.
