import AppKit

/// Adds controls to the AppKit window owned by the frozen macvk VO.
/// The VO continues to own its delegate, video view, surface, and swapchain.
@MainActor
final class VideoPresentation: NSObject {
    private weak var window: NSWindow?
    private let overlay: PlayerOverlay
    private let close: () -> Void
    private let statusChanged: (Int?, Bool) -> Void
    private var previousBackgroundMovable: Bool?
    private var previousTitleVisibility: NSWindow.TitleVisibility?
    private var previousTitlebarTransparent: Bool?
    private var previousFullSizeContentView: Bool?
    private var previousMouseMovedEvents: Bool?
    private var previousButtonVisibility:
        [NSWindow.ButtonType: Bool] = [:]


    private let chromeButtons: [NSWindow.ButtonType] = [
        .closeButton,
        .miniaturizeButton,
        .zoomButton
    ]

    // GUI-FIX-003-A: home and playback share one native window.
    private let homeSize = NSSize(width: 640, height: 360)
    private var lastIdleState: Bool?
    private var pendingHomeResize = false
    private var lastVideoSize: NSSize?
    private var pendingVideoSize: NSSize?
    var automaticHomeSizing = true

    init(overlay: PlayerOverlay, close: @escaping () -> Void, statusChanged: @escaping (Int?, Bool) -> Void) {
        self.overlay = overlay
        self.close = close
        self.statusChanged = statusChanged
    }

    var activeWindow: NSWindow? { window }

    func attach(windowID: Int64?) {
        if let window, identity(of: window) == windowID { return }
        detach()
        guard let windowID,
              // The frozen VO exposes the object address as window-id. Match
              // it against live windows; never dereference the returned number.
              let window = NSApp.windows.first(where: { identity(of: $0) == windowID }),
              let content = window.contentView else { return }

        self.window = window

        previousTitleVisibility = window.titleVisibility
        previousTitlebarTransparent =
            window.titlebarAppearsTransparent

        previousFullSizeContentView =
            window.styleMask.contains(.fullSizeContentView)

        previousMouseMovedEvents =
            window.acceptsMouseMovedEvents

        for type in chromeButtons {
            if let button = window.standardWindowButton(type) {
                previousButtonVisibility[type] =
                    button.isHidden
            }
        }

        applyWindowAppearance(window)

        previousBackgroundMovable =
            window.isMovableByWindowBackground
        window.isMovableByWindowBackground = false
        window.contentMinSize = NSSize(width: 480, height: 280)
        overlay.frame = content.bounds
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay, positioned: .above, relativeTo: nil)

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(windowChanged), name: NSWindow.didEnterFullScreenNotification, object: window)
        center.addObserver(self, selector: #selector(windowChanged), name: NSWindow.didExitFullScreenNotification, object: window)
        center.addObserver(self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: window)
        center.addObserver(
            self,
            selector: #selector(chromeWindowChanged),
            name: NSWindow.didBecomeKeyNotification,
            object: window
        )

        center.addObserver(
            self,
            selector: #selector(chromeWindowChanged),
            name: NSWindow.didResignKeyNotification,
            object: window
        )

        windowChanged()
    }

    @objc private func chromeWindowChanged() {
        updateChromeVisibility()
    }

    func updateGeometry(
        idle: Bool,
        width: Int64?,
        height: Int64?
    ) {
        guard automaticHomeSizing, window != nil else { return }

        let initial = lastIdleState == nil
        let changed = lastIdleState != idle

        lastIdleState = idle

        if idle {
            guard changed else { return }

            lastVideoSize = nil
            pendingVideoSize = nil
            restoreHomeSize(animated: !initial)
            return
        }

        pendingHomeResize = false

        guard let width, let height,
              width > 0, height > 0 else { return }

        let videoSize = NSSize(
            width: CGFloat(width),
            height: CGFloat(height)
        )

        guard lastVideoSize != videoSize else { return }

        lastVideoSize = videoSize
        resizeForVideo(videoSize)
    }

    private func resizeForVideo(_ videoSize: NSSize) {
        guard automaticHomeSizing, let window else { return }

        if window.styleMask.contains(.fullScreen) {
            pendingVideoSize = videoSize
            return
        }

        pendingVideoSize = nil

        guard let screen = window.screen ?? NSScreen.main else {
            return
        }

        let backingScale = max(1, screen.backingScaleFactor)
        let visible = screen.visibleFrame

        let nativeWidth = videoSize.width / backingScale
        let nativeHeight = videoSize.height / backingScale

        let decoration = window.frameRect(
            forContentRect: NSRect(
                origin: .zero,
                size: .zero
            )
        ).size

        let maximumWidth = max(
            1, visible.width * 0.85 - decoration.width
        )

        let maximumHeight = max(
            1, visible.height * 0.85 - decoration.height
        )

        let fit = min(
            1,
            min(
                maximumWidth / nativeWidth,
                maximumHeight / nativeHeight
            )
        )

        let contentSize = NSSize(
            width: (nativeWidth * fit).rounded(),
            height: (nativeHeight * fit).rounded()
        )

        let frameSize = window.frameRect(
            forContentRect: NSRect(
                origin: .zero,
                size: contentSize
            )
        ).size

        let old = window.frame

        var target = NSRect(
            x: old.midX - frameSize.width / 2,
            y: old.midY - frameSize.height / 2,
            width: frameSize.width,
            height: frameSize.height
        )

        target.origin.x = max(
            visible.minX,
            min(target.minX, visible.maxX - target.width)
        )

        target.origin.y = max(
            visible.minY,
            min(target.minY, visible.maxY - target.height)
        )

        guard abs(old.width - target.width) > 1
            || abs(old.height - target.height) > 1
        else { return }

        let reduceMotion =
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        window.setFrame(
            target,
            display: true,
            animate: !reduceMotion
        )
    }

    private func restoreHomeSize(animated: Bool) {
        guard automaticHomeSizing, let window else { return }

        if window.styleMask.contains(.fullScreen) {
            pendingHomeResize = true
            return
        }

        pendingHomeResize = false

        let old = window.frame

        let content = NSRect(
            origin: .zero,
            size: homeSize
        )

        let size = window.frameRect(forContentRect: content).size

        var target = NSRect(
            x: old.midX - size.width / 2,
            y: old.midY - size.height / 2,
            width: size.width,
            height: size.height
        )

        if let visible = window.screen?.visibleFrame {
            target.origin.x = max(
                visible.minX,
                min(target.minX, visible.maxX - target.width)
            )
            target.origin.y = max(
                visible.minY,
                min(target.minY, visible.maxY - target.height)
            )
        }

        guard abs(old.width - target.width) > 1
            || abs(old.height - target.height) > 1
        else { return }

        let reduceMotion =
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        window.setFrame(
            target,
            display: true,
            animate: animated && !reduceMotion
        )
    }

    private func applyWindowAppearance(_ window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else {
            return
        }

        if !window.styleMask.contains(.fullSizeContentView) {
            window.styleMask.insert(.fullSizeContentView)
        }


        if window.titleVisibility != .hidden {
            window.titleVisibility = .hidden
        }

        if !window.titlebarAppearsTransparent {
            window.titlebarAppearsTransparent = true
        }

        updateChromeVisibility()
    }

    private func updateChromeVisibility() {
        guard let window,
              !window.styleMask.contains(.fullScreen)
        else { return }

        if let systemBar =
            window.standardWindowButton(.closeButton)?.superview,
           systemBar.alphaValue != 0 {
            systemBar.alphaValue = 0
        }

        for type in chromeButtons {
            guard let button =
                window.standardWindowButton(type)
            else { continue }

            if !button.isHidden {
                button.isHidden = true
            }
        }
    }

    func toggleFullscreen() {
        window?.toggleFullScreen(nil)
    }

    func detach() {
        NotificationCenter.default.removeObserver(self)
        if let window,
           let previousBackgroundMovable {
            window.isMovableByWindowBackground =
                previousBackgroundMovable
        }
        previousBackgroundMovable = nil

        if let window {
            if let previousTitleVisibility {
                window.titleVisibility = previousTitleVisibility
            }

            if let previousTitlebarTransparent {
                window.titlebarAppearsTransparent =
                    previousTitlebarTransparent
            }
        }

        if let window {
            if let previousFullSizeContentView,
               !window.styleMask.contains(.fullScreen) {
                if previousFullSizeContentView {
                    window.styleMask.insert(.fullSizeContentView)
                } else {
                    window.styleMask.remove(.fullSizeContentView)
                }
            }

            if let previousMouseMovedEvents {
                window.acceptsMouseMovedEvents =
                    previousMouseMovedEvents
            }

            for (type, hidden) in previousButtonVisibility {
                window.standardWindowButton(type)?
                    .isHidden = hidden
            }
        }

        previousFullSizeContentView = nil
        previousMouseMovedEvents = nil
        previousButtonVisibility.removeAll()

        previousTitleVisibility = nil
        previousTitlebarTransparent = nil

        overlay.removeFromSuperview()
        window = nil
        lastIdleState = nil
        pendingHomeResize = false
        lastVideoSize = nil
        pendingVideoSize = nil
    }

    @objc private func closeWindow() { close() }

    @objc private func windowChanged() {
        if let window {
            applyWindowAppearance(window)
        }

        window?.isMovableByWindowBackground = false
        // AppKit can recreate the system buttons when the window's style changes.
        window?.standardWindowButton(.closeButton)?.target = self
        window?.standardWindowButton(.closeButton)?.action = #selector(closeWindow)
        statusChanged(window?.windowNumber, window?.styleMask.contains(.fullScreen) ?? false)

        if pendingHomeResize,
           lastIdleState == true,
           window?.styleMask.contains(.fullScreen) == false {
            restoreHomeSize(animated: true)
        } else if let pendingVideoSize,
                  lastIdleState == false,
                  window?.styleMask.contains(.fullScreen) == false {
            resizeForVideo(pendingVideoSize)
        }
    }

    @objc private func windowClosed() {
        detach()
        statusChanged(nil, false)
    }

    private func identity(of window: NSWindow) -> Int64 {
        Int64(Int(bitPattern: Unmanaged.passUnretained(window).toOpaque()))
    }
}
