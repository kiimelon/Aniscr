# Rendering

| Boundary | Implementation in Aniscr 0.1 |
| --- | --- |
| Player API | The public libmpv client API manages options, commands, events and properties in the Aniscr process. |
| Public render API | The frozen header lists OpenGL, software and Direct3D 11. The app does not create an `mpv_render_context`. |
| Native video output | mpv's `gpu-next` VO drives libplacebo. |
| GPU API and context | Vulkan via mpv's `macvk` context. Frozen MoltenVK maps Vulkan to Metal. |
| Native presentation | `macvk` creates the mpv AppKit `NSWindow`, video view, `CAMetalLayer` and Vulkan swapchain. Aniscr adds AppKit controls inside that window. |

The frozen `macvk` implementation creates a surface from its own layer using `vkCreateMetalSurfaceEXT`. Its configuration path calls mpv's Swift window code on the main queue. The macOS VO has no use of the inbound `--wid` option. The public `window-id` property reports the address of the existing native window in this particular mpv build. Aniscr compares it to the identities of the actual windows in `NSApp.windows` on the main thread. It never dereferences the ID, changes the VO delegate, or moves the rendered view or layer.

The project fixes `vo=gpu-next`, `gpu-api=vulkan` and `gpu-context=macvk`. Runtime telemetry reads `current-vo` and `current-gpu-context`. It reports Vulkan only when the active context is `macvk`, which is defined as Vulkan in the frozen source. The validation harness records the runtime response along with the MoltenVK device and swapchain logs and rendered PNG frames. The linked Apple OpenGL framework is part of the frozen dependency closure. This build has no OpenGL fallback.

Native macvk handles backing-scale changes, window resizing and fullscreen transitions. The controller gives its playback overlay a flexible width and height. It lets the original video view receive the remaining input and keeps the same VO window across idle and file replacement. Aniscr avoids a parallel render thread, a custom Metal renderer and frame transfers between processes.

The IINA source shows a proven separation between the player/controller, public Render API setup and video view. It uses the OpenGL Render API and its own view. Aniscr follows the lifecycle separation while using mpv's existing native Vulkan VO for video. [IINA MPVController](https://github.com/iina/iina/blob/develop/iina/MPVController.swift) · [IINA VideoView](https://github.com/iina/iina/blob/develop/iina/VideoView.swift)

The `vo-passes` values are mpv GPU pass measurements in nanoseconds. The JSON preserves separate fresh-frame and redraw pass groups, marks unavailable timing fields, and reports the sum of positive fresh-pass timings when the whole group has a sample. They exclude end-to-end display latency. Nominal FPS comes from the container, and filter FPS is an estimate. Exact presented FPS is unavailable through the engine properties used here. [Frozen public Render API](https://github.com/mpv-player/mpv/blob/v0.42.0/include/mpv/render.h) · [Native macvk context](https://github.com/mpv-player/mpv/blob/v0.42.0/video/out/vulkan/context_mac.m) · [Native macOS window implementation](https://github.com/mpv-player/mpv/blob/v0.42.0/video/out/mac_common.swift)
