# BENCH2-001 — GPU Timing and Queue Submission

- Closed: 2026-12-10
- Status: ACCEPTED_WITH_LIMITATIONS
- Optimization sequence: 002
- Frozen engine: 051150b5922d11802af6ac0f65e57b84ce45690d
- Previous optimization: BENCH2-002
- Product: Aniscr 0.1 (1), ARM64, macOS 12.0

## Implementation

- Disable unnecessary Vulkan GPU timing during normal playback.
- Use asynchronous MoltenVK queue submission during normal playback.
- Preserve GPU timing and synchronous submission in benchmark mode.
- Preserve explicit environment overrides.
- Preserve the eight-thread software decoder configuration.
- Build the modified libplacebo object in an isolated engine root.
- Keep all original frozen engine artifacts unchanged.

## Validated performance

| Metric | Before | After | Change |
|---|---:|---:|---:|
| CLI kernel CPU / 60s | 1.997319s | 1.773793s | -11.19% |
| App kernel CPU / 60s | 2.087456s | 1.845394s | -11.60% |
| App user CPU / 60s | 4.349935s | 4.167801s | -4.19% |
| App total CPU | 10.728986% | 10.018390% | -6.62% |
| App footprint | 497.839872 MiB | 496.579247 MiB | -0.25% |

Cross-media screening:

- Six materials, software and hardware decoding.
- Valid runs: 24/24; comparable pairs: 12/12.
- Kernel CPU reduction: 8.84%–14.06%.
- Hardware decoding mean total CPU reduction: 8.43%.
- Software decoding mean total CPU reduction: 3.00%.
- Footprint changes: -0.31% to +0.19%.
- No decoder or output frame drops during measured runs.

The cross-media averages are unweighted scenario averages.
Cross-media results are single-round screening observations.

## Acceptance

- Real App performance: 9/9 valid.
- Primary quality screen: 12/12 passed.
- Render screenshots: 12/12 pixel-identical in tested RGB format.
- Repeat quality screen: 11/12 display comparisons passed.
- M01 SW repeat display comparison invalidated by window movement.
  The user confirmed moving the window between displays.
  Exact cause remains unverified; render comparisons remained identical.
- Apple Development signature and Hardened Runtime: PASS.
- Product artifact audit: PASS.
- Automated runtime acceptance: 3/3.
- Normal launch manual acceptance: 7/7, user confirmed.
- Frozen engine integrity: PASS.

## Limitations and Release follow-up

- Historical kernel target of 1.691676s/60s was not reached.
- IINA historical reference was not retested.
- Idle wakeups increased 6.82% in the M03 App comparison;
  this remains within observed sample variability.
- MoltenVK internal asynchronous configuration was not independently read back.
- Normal launch functionality was manually tested, but its internal
  runtime configuration was not independently read back.
- Fixed-frame RGB screenshot comparison does not establish full HDR/EDR
  or dynamic presentation equivalence.
- Final signed build passed audit and lifecycle tests; performance results
  derive from the validated experimental candidate.
- The updated signing build script has not been rerun end-to-end.
- Incremental build requires the existing frozen engine and Meson build database.
- Long-duration stability, high-load materials, dynamic HDR and M01 SW
  display follow-up remain Release acceptance tasks.

## Evidence

- EXP-005B-04-20261209-204043
- EXP-006A-20261209-211236
- EXP-006B-20261209-211414
- EXP-006C-20261209-214239
- EXP-006D-20261210-102205
- EXP-006D-20261210-124307
- Product build: build/BENCH2-001/20261210-125157
- Runtime: CLOSE-02-20261210-130318

Final signed App SHA256:

3aed83cd39d00fcd99b7f8f9acff8d1aba8e4cdff519de1d4e9611ab04c32678

## Rebuild

    python3 -B scripts/build-aniscr-optimized.py
