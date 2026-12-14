# HDR and Color Validation Milestone

Date: 2026-12-14
Status: ACCEPTED_WITH_LIMITATIONS

## Completed

- Adaptive HDR output based on display EDR capability.
- Restored extended highlight range in independent HDR playback.
- Verified SDR fallback on the external LG display.
- Verified SDR, HDR10 and Dolby Vision Profile 8.1 rendering.
- Verified 9 of 9 hardware/software screenshot pairs.
- Collected 18 valid rendered-window screenshots.
- Preserved the original adaptive tone mapping strategy.

## Measured Improvements

Controlled HDR system capture:

- Previous maximum linear Y: 0.982113.
- Adaptive HDR maximum linear Y: 9.563652.
- QuickTime reference maximum linear Y: 10.038471.
- Highlight patches above SDR white: 0 to 4.

These results describe system capture values, not physical luminance.

## Rejected Candidates

- Fixed 100-nit target peak.
- Alternative tone mapping algorithms.
- Disabled dynamic peak detection.

Independent fixtures demonstrated insufficient generalization
or rendering regressions. No candidate was integrated.

## Remaining Work

- Resolve SDR-to-HDR switching while remaining fullscreen.
- Refine SDR color accuracy.
- Improve HDR-to-SDR tone mapping across diverse scenes.
- Validate live display migration.
- Expand Dolby Vision profile coverage.
- Complete physical display and performance validation.

## Release Decision

This is an intermediate development milestone.
Further HDR and color refinement is required.
Do not merge or freeze this branch as a production release yet.
