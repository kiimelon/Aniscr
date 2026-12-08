# Aniscr Native Playback Foundation

Aniscr 0.1 (1) is a single-window Swift and AppKit macOS player. The shared Xcode scheme builds an ARM64 application with bundle identifier `studio.remio.aniscr` and a macOS 12.0 deployment target.

| Component | Responsibility |
| --- | --- |
| `main.swift` | AppKit startup, Launch Services document events, launch arguments and coordinated termination. |
| `PlayerController.swift` | Native menu and panel actions, playback commands and application of engine state to the controls. |
| `PlayerOverlay.swift` | The transport, timeline, volume, empty state and playback errors. |
| `VideoPresentation.swift` | Attaches the overlay to the existing native VO window. Routes the close button, observes native fullscreen changes and leaves the VO's delegate and video view in place. |
| `MediaEngine.swift` | Creates and destroys the primary libmpv handle, submits commands and converts events into UI state. |
| `Telemetry.swift` | Copies native property values and constructs an on-demand versioned JSON snapshot. |

The engine's private serial queue owns the client handle and every borrowed event or property pointer. The libmpv wakeup callback signals a dispatch source. The consumer drains events without blocking the main thread. It publishes changes to controls as they arrive and coalesces position-only updates to approximately five per second. There is no polling timer when the app is idle. The frozen VO owns its render thread and dispatches its AppKit work to the main queue.

Open File, Launch Services, the executable's file argument and file drops use the same local-file path. The underlying macvk view receives drag data and publishes the `dropped-files` property. Aniscr opens the first local file. Loading uses a replace command, and stop or end of media returns to the empty player in the same window. The host focus and close controls belong to the single player window. Closing it quits Aniscr.

On quit, the application delegate cancels the first termination request and starts shutdown on the engine queue. AppKit continues to process events while macvk destroys its surface and closes its window on the main queue. The engine unregisters its wakeup callback, destroys the primary handle and removes any owned benchmark socket. The app then reissues termination. This also covers IPC `quit`, including a quit during playback.

## Playback telemetry and external control

**File → Export Playback Telemetry…** saves a single UTF-8 JSON object. Schema version 1 uses seconds for position, duration and signed A/V offset, pixels for dimensions and milliseconds for GPU pass sums. The strings `unavailable` and `no` have separate meanings. `no` is the engine's explicit report that hardware decoding is off. `unavailable` means the relevant measurement or property is unavailable. The monotonic clock permits relative comparison within a run. Each sample reads several live properties and may straddle a frame boundary.

The optional benchmark socket exposes mpv's newline-delimited local JSON IPC. Use a new absolute socket path in a private directory owned by the current user. The directory must have mode 0700 and the path must fit in a macOS Unix-domain address. IPC is disabled during ordinary startup.

```sh
session_dir="$(mktemp -d /tmp/aniscr.XXXXXX)"
app="$PWD/build/WO-GUI-001/DerivedData/Build/Products/Release/Aniscr.app"
"$app/Contents/MacOS/Aniscr" --benchmark-socket "$session_dir/mpv" "/absolute/path/to/video.mkv"
```

Connect from a second process to the same socket path. Each line is one request. The same wire interface supports the following commands.

```json
{"command":["loadfile","/absolute/path/to/video.mkv","replace"],"request_id":1}
{"command":["set_property","pause",true],"request_id":2}
{"command":["seek",5.2,"absolute+exact"],"request_id":3}
{"command":["set_property","pause",false],"request_id":4}
{"command":["script-message","aniscr-snapshot","sample-1"],"request_id":5}
{"command":["get_property","user-data/aniscr/telemetry"],"request_id":6}
{"command":["stop"],"request_id":7}
{"command":["quit"],"request_id":8}
```

After requesting a snapshot, observe or read `user-data/aniscr/telemetry` until its JSON-encoded string has the matching `request_id`. The envelope's `snapshot` value has the same fields as the File menu export. Request and collect snapshots sequentially because the property holds the latest response. `user-data/aniscr/presentation` carries the AppKit window number and the last completed native fullscreen state. The command set is intended for a trusted local benchmark. Treat the private IPC socket as an instance-control endpoint.

The app does not install a continuous metrics sampler. A benchmark chooses its own collection cadence. See the [mpv JSON IPC protocol](https://github.com/mpv-player/mpv/blob/v0.42.0/DOCS/man/ipc.rst).
