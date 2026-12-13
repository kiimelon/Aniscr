# Functional Edition 1.0

Acceptance date: 2026-12-13

Decision: ACCEPTED_WITH_LIMITATIONS

This is an engineering milestone, not a public product release.

## Tested identity

- Source commit: `00985a09ab9edf624d848c97cd95c240d16176e5`
- Executable SHA-256: `24f91b902180cadb0d061f1b27265daaf6928ea8420b13033e93e089a87a9698`
- Engine: frozen Cumulative-V2

## Acceptance

- Integrated F1/F2/F3 regression: 19/19, 25/25, 25/25 (69/69).
- Synthetic format compatibility: 6/6.
- Consecutive media switches: 100/100.
- Endurance: 3600.14 seconds, 704 samples, 60 observed wraps.
- Active sample fraction: 1.0; decoder drop increments: 0.
- Steady RSS median growth: 6.07 MiB; mean sampled RSS: 200.57 MiB.
- Mean sampled CPU: 16.17 percent.
- Operator-reported MBP manual acceptance: 11/11, including mounted NAS playback and screenshot saving.
- Original automated F4 result: REVIEW (retained unchanged).

## Reviewed limitations

The operator's read-only drop analysis observed 12 output drop increments in eight sample intervals, with eight output counter resets. Three increments were classified near an observed loop boundary and nine away, using a six-second proximity rule. Sampling resolution does not establish exact drop times, total frame loss or root cause. No decoder drop increment or sustained stall was reported. This is accepted for the functional milestone and retained for later rendering regression review.

The long test used a diagnostic IPC interface with ordinary-mode GPU settings, not a matched normal Release performance baseline. Real-title coverage is limited; automated NAS coverage was not performed. Manual NAS playback was reported successful, not an exhaustive network resilience test. Color accuracy, physical HDR/Dolby Vision output, subtitle appearance across formats, older macOS compatibility, distribution licensing and App Store eligibility are not certified by this milestone.

No source or executable rebuild is required for this freeze. Original runtime evidence and media remain in the local audit archive, not in Git. The archive branch adds this acceptance note; the annotated version tag points to the exact tested source commit.
