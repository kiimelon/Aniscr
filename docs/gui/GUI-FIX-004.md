# GUI-FIX-004 — Immersive Window Presentation

Date: 2026-12-12

Status: ACCEPTED

## Final design

- Hide playback controls while idle.
- Show playback controls during active and paused playback.
- Hide native title text and titlebar background.
- Hide native traffic-light window buttons.
- Remove custom titlebar hover monitoring.
- Preserve native window movement, resizing and fullscreen.
- Preserve keyboard-based window closing and application quit.
- No new polling timers.
- Keep the existing static media engine unchanged.

## Root cause

mpv owns a separate NSVisualEffectView titlebar and its own
mouse-driven visibility mechanism.

Changing NSWindow appearance alone did not suppress the
mpv-managed titlebar.

The accepted implementation disables mpv titlebar presentation
through the border option and manages native chrome visibility
at the application presentation layer.

## Acceptance

- R4 core acceptance: 4/4 PASS.
- R6 final user acceptance: 7/7 PASS.
- Release signing: PASS.
- Validated source identity: PASS.

## Evidence

/Users/keelon/AniscrAudit/builds/GUI-FIX-004-R6/20261212-103001

Release executable SHA256:

29031ccd597a2a780b13ffea0a942d41bca55470741c24bd46c7f10be92e9e73

## Limitations

- Custom window control components are deferred.
- Native macOS fullscreen system chrome is not forcibly replaced.
- Quantitative performance regression remains pending.
- OPT-006-C3 is not included in this change.
- C3 memory benefits must be confirmed against the new GUI baseline.
