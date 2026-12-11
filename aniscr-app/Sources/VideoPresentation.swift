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

    // GUI-FIX-003-A: home and playback share one native window.
    private let homeSize = NSSize(width: 640, height: 360)
    private var lastIdleState: Bool?
    private var pendingHomeResize = false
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
        windowChanged()
    }

    func updateGeometry(idle: Bool) {
        guard automaticHomeSizing, window != nil else { return }

        if lastIdleState == idle { return }

        let initial = lastIdleState == nil
        lastIdleState = idle
        pendingHomeResize = false

        if idle {
            restoreHomeSize(animated: !initial)
        }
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
        overlay.removeFromSuperview()
        window = nil
        lastIdleState = nil
        pendingHomeResize = false
    }

    @objc private func closeWindow() { close() }

    @objc private func windowChanged() {
        window?.isMovableByWindowBackground = false
        // AppKit can recreate the system buttons when the window's style changes.
        window?.standardWindowButton(.closeButton)?.target = self
        window?.standardWindowButton(.closeButton)?.action = #selector(closeWindow)
        statusChanged(window?.windowNumber, window?.styleMask.contains(.fullScreen) ?? false)

        if pendingHomeResize,
           lastIdleState == true,
           window?.styleMask.contains(.fullScreen) == false {
            restoreHomeSize(animated: true)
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
