import AppKit
import UniformTypeIdentifiers

@MainActor
final class PlayerController: NSObject, NSMenuItemValidation {
    private let overlay = PlayerOverlay()
    private var state = PlaybackState()
    private var keyMonitor: Any?
    private var sliderMouseMonitor: Any?
    private let audioTracksMenu = NSMenu(title: "Audio Track")
    private let subtitleTracksMenu = NSMenu(title: "Subtitle Track")
    private let playlistItemsMenu = NSMenu(title: "Queue")
    private let historyItemsMenu = NSMenu(title: "Recent Files")

    private struct SliderGesture {
        let name: String
        let slider: NSSlider
        let window: NSWindow
        let wasMovable: Bool
        let initialOrigin: NSPoint
        let initialValue: Double
        var dragEvents = 0
        var windowMoved = false
    }

    private var sliderGesture: SliderGesture?

    private let sliderTrace =
        ProcessInfo.processInfo.environment[
            "ANISCR_GUI_FIX_TRACE"
        ] == "1"

    private var openPanel: NSOpenPanel?
    private var activeDialog: NSSavePanel?
    private var terminating = false
    private var lastHDRDisplayAvailability: Bool?

    private func updateHDRDisplayAvailability() {
        guard !terminating else { return }
        let available = (presentation.activeWindow?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1) > 1
        guard lastHDRDisplayAvailability != available else { return }
        lastHDRDisplayAvailability = available
        engine.setHDRDisplayAvailable(available)
    }

    @objc private func hdrScreenChanged(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window !== presentation.activeWindow { return }
        updateHDRDisplayAvailability()
    }
    private lazy var engine = MediaEngine { [weak self] in self?.receive($0) }
    private lazy var presentation = VideoPresentation(
        overlay: overlay,
        close: { NSApp.terminate(nil) },
        statusChanged: { [weak self] windowNumber, fullscreen in
            self?.overlay.setFullscreen(fullscreen)
            self?.engine.setBenchmarkPresentation(windowNumber: windowNumber, fullscreen: fullscreen)
            self?.updateHDRDisplayAvailability()
        }
    )

    func start(socket: String?, file: URL?) {
        installMenu()
        bind(overlay.openButton, to: #selector(openFile))
        bind(overlay.playButton, to: #selector(togglePause))
        bind(overlay.stopButton, to: #selector(stop))
        bind(overlay.seekSlider, to: #selector(seek(_:)))
        bind(overlay.volumeSlider, to: #selector(setVolume(_:)))
        bind(overlay.muteButton, to: #selector(toggleMute))
        bind(overlay.fullscreenButton, to: #selector(toggleFullscreen))

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, !self.state.idle, event.window === self.presentation.activeWindow,
                  event.window?.attachedSheet == nil,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return event }
            if event.window?.firstResponder is NSControl { return event }
            switch event.keyCode {
            case 49:
                if !event.isARepeat { self.togglePause() }
            case 123:
                _ = self.performFunctionalAction("seek-relative", "-5")
            case 124:
                _ = self.performFunctionalAction("seek-relative", "5")
            default: return event
            }
            return nil
        }
        installSliderMouseMonitor()

        presentation.automaticHomeSizing = socket == nil
        engine.start(benchmarkSocket: socket, initialFile: file)
        NotificationCenter.default.addObserver(self, selector: #selector(hdrScreenChanged(_:)),
                                               name: NSWindow.didChangeScreenNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(hdrScreenChanged(_:)),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }



    // GUI-FIX-001-C: own the complete slider gesture.
    private func installSliderMouseMonitor() {
        guard sliderMouseMonitor == nil else { return }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sliderWindowInterrupted(_:)),
            name: NSWindow.didResignKeyNotification,
            object: nil
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(sliderWindowInterrupted(_:)),
            name: NSWindow.willCloseNotification,
            object: nil
        )

        sliderMouseMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [
                .leftMouseDown,
                .leftMouseDragged,
                .leftMouseUp
            ]
        ) { [weak self] event in
            guard let self, !self.terminating else {
                return event
            }

            return self.routeSliderEvent(event)
        }
    }

    @objc private func sliderWindowInterrupted(
        _ notification: Notification
    ) {
        guard let gesture = sliderGesture,
              let window = notification.object as? NSWindow,
              window === gesture.window
        else { return }

        finishSliderGesture(commit: false)
    }

    private func routeSliderEvent(
        _ event: NSEvent
    ) -> NSEvent? {

        switch event.type {
        case .leftMouseDown:
            if sliderGesture != nil {
                finishSliderGesture(commit: false)
            }

            guard let window = presentation.activeWindow,
                  event.window === window,
                  window.attachedSheet == nil,
                  overlay.window === window
            else { return event }

            let sliders: [(String, NSSlider)] = [
                ("seek", overlay.seekSlider),
                ("volume", overlay.volumeSlider)
            ]

            for (name, slider) in sliders {
                guard !slider.isHiddenOrHasHiddenAncestor
                else { continue }

                let point = slider.convert(
                    event.locationInWindow,
                    from: nil
                )

                guard slider.bounds.contains(point)
                else { continue }

                guard slider.isEnabled else {
                    return nil
                }

                if !window.isKeyWindow {
                    window.makeKey()
                }

                sliderGesture = SliderGesture(
                    name: name,
                    slider: slider,
                    window: window,
                    wasMovable: window.isMovable,
                    initialOrigin: window.frame.origin,
                    initialValue: slider.doubleValue
                )

                overlay.trackingSlider = slider
                window.isMovable = false

                if sliderTrace {
                    NSLog(
                        "GUI-FIX-C BEGIN \(name) " +
                        "value=\(slider.doubleValue) " +
                        "movable=\(window.isMovable) " +
                        "backgroundMovable=\(window.isMovableByWindowBackground)"
                    )
                }

                updateSliderGesture(event)
                return nil
            }

            return event

        case .leftMouseDragged:
            guard sliderGesture != nil else {
                return event
            }

            sliderGesture?.dragEvents += 1
            updateSliderGesture(event)
            return nil

        case .leftMouseUp:
            guard sliderGesture != nil else {
                return event
            }

            updateSliderGesture(event)
            finishSliderGesture(commit: true)
            return nil

        default:
            return event
        }
    }

    private func updateSliderGesture(_ event: NSEvent) {
        guard var gesture = sliderGesture else { return }

        let slider = gesture.slider

        guard slider.isEnabled,
              slider.window === gesture.window
        else {
            finishSliderGesture(commit: false)
            return
        }

        let location: NSPoint

        if event.window === gesture.window {
            location = event.locationInWindow
        } else {
            location = gesture.window.convertPoint(
                fromScreen: NSEvent.mouseLocation
            )
        }

        let point = slider.convert(location, from: nil)

        let inset = max(0, slider.knobThickness / 2)
        let left = slider.bounds.minX + inset
        let right = slider.bounds.maxX - inset

        let span = max(1, right - left)

        let ratio = Double(
            max(0, min(1, (point.x - left) / span))
        )

        let value = slider.minValue
            + ratio * (slider.maxValue - slider.minValue)

        if gesture.window.frame.origin
            != gesture.initialOrigin {
            gesture.windowMoved = true
        }

        sliderGesture = gesture

        if slider.doubleValue != value {
            slider.doubleValue = value

            if slider === overlay.volumeSlider {
                setVolume(slider)
            }
        }
    }

    private func finishSliderGesture(commit: Bool) {
        guard let gesture = sliderGesture else { return }

        sliderGesture = nil

        if commit,
           gesture.slider === overlay.seekSlider,
           gesture.slider.isEnabled {
            seek(gesture.slider)
        }

        let moved = gesture.windowMoved
            || gesture.window.frame.origin
                != gesture.initialOrigin

        if sliderTrace {
            NSLog(
                "GUI-FIX-C END \(gesture.name) " +
                "initial=\(gesture.initialValue) " +
                "final=\(gesture.slider.doubleValue) " +
                "dragEvents=\(gesture.dragEvents) " +
                "windowMoved=\(moved) " +
                "commit=\(commit)"
            )
        }

        overlay.trackingSlider = nil
        gesture.window.isMovable = gesture.wasMovable
    }

    func open(_ url: URL) {
        guard !terminating else { return }
        guard isReadableMedia(url) else { overlay.showError("The selected file is unavailable or unreadable."); return }
        overlay.showError(nil)
        engine.open(url)
    }

    func openFiles(_ urls: [URL], append: Bool = false) {
        guard !terminating, !urls.isEmpty else { return }
        guard urls.allSatisfy({ isReadableMedia($0) }) else {
            overlay.showError("One or more selected files are unavailable or unreadable."); return
        }
        overlay.showError(nil)
        engine.openFiles(urls, append: append)
    }

    private func isReadableMedia(_ url: URL) -> Bool {
        guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path) else { return false }
        // Follow mounted local volumes and symlinks, but do not hand directories to the demuxer.
        return (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    func reopen() {
        presentation.activeWindow?.makeKeyAndOrderFront(nil)
    }

    func shutdown(finished: @escaping @MainActor @Sendable () -> Void) {
        finishSliderGesture(commit: false)
        NotificationCenter.default.removeObserver(self)
        terminating = true
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil

        if let sliderMouseMonitor {
            NSEvent.removeMonitor(sliderMouseMonitor)
        }
        sliderMouseMonitor = nil
        openPanel?.cancel(nil)
        activeDialog?.cancel(nil)
        presentation.detach()
        engine.shutdown(finished: finished)
    }

    private func receive(_ event: EngineEvent) {
        guard !terminating else { return }
        switch event {
        case .state(let state):
            let tracksChanged = self.state.tracks != state.tracks || self.state.idle != state.idle
            let playlistChanged = self.state.playlist != state.playlist
            let historyChanged = self.state.history != state.history
            self.state = state
            if tracksChanged { rebuildTrackMenus() }
            if playlistChanged || historyChanged { rebuildLibraryMenus() }
            presentation.attach(windowID: state.windowID)
            if lastHDRDisplayAvailability == nil { updateHDRDisplayAvailability() }
            overlay.update(state)
            presentation.updateGeometry(
                idle: state.idle,
                width: state.displayWidth,
                height: state.displayHeight
            )
            if !state.forceWindow && state.windowID == nil {
                showFatal("The Vulkan playback window could not be opened.")
            }
        case .loadStarted:
            overlay.showError(nil)
        case .droppedFiles(let urls):
            openFiles(urls)
        case .functionalAction(let requestID, let action, let value):
            let accepted = performFunctionalAction(action, value)
            engine.acknowledgeFunctionalAction(requestID, accepted: accepted)
        case .mediaInfo(let text):
            showMediaInformation(text)
        case .error(let message):
            overlay.showError(message)
        case .fatal(let message):
            showFatal(message)
        case .shutdown:
            NSApp.terminate(nil)
        }
    }

    private func showFatal(_ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Aniscr Could Not Start"
        alert.informativeText = message
        alert.runModal()
        NSApp.terminate(nil)
    }

    private func bind(_ control: NSControl, to action: Selector) {
        control.target = self
        control.action = action
    }

    @objc private func openFile() { chooseFiles(append: false) }

    @objc private func appendFiles() { chooseFiles(append: true) }

    private func chooseFiles(append: Bool) {
        guard let window = presentation.activeWindow, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = append ? "Add to Playlist" : "Open"
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self] response in
            self?.openPanel = nil
            if response == .OK { self?.openFiles(panel.urls, append: append) }
        }
    }

    @objc private func togglePause() {
        guard !state.idle else { return }
        engine.command(["cycle", "pause"])
    }

    @objc private func stop() {
        engine.command(["stop"])
    }

    @objc private func seek(_ slider: NSSlider) {
        guard !state.idle, state.seekable, let duration = state.duration else { return }
        engine.command(["seek", String(max(0, min(duration, slider.doubleValue))), "absolute+exact"])
    }

    @objc private func setVolume(_ slider: NSSlider) {
        engine.command(["set", "volume", String(slider.doubleValue)])
    }

    @objc private func toggleMute() {
        engine.command(["cycle", "mute"])
    }

    @objc private func toggleFullscreen() {
        presentation.toggleFullscreen()
    }

    @objc private func closeWindow() {
        NSApp.terminate(nil)
    }

    @objc private func exportTelemetry() {
        guard let window = presentation.activeWindow, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "Aniscr Playback.json"
        activeDialog = panel
        panel.beginSheetModal(for: window) { [weak self] response in
            self?.activeDialog = nil
            if response == .OK, let url = panel.url { self?.engine.exportTelemetry(to: url) }
        }
    }

    // Native menu actions and the private benchmark endpoint share this dispatcher.
    // A dispatch acknowledgement is not proof that the asynchronous mpv command succeeded.
    @discardableResult
    private func performFunctionalAction(_ action: String, _ value: String) -> Bool {
        guard !terminating else { return false }
        if action == "settings-apply" {
            guard state.preferencesReady, let data = value.data(using: .utf8),
                  let preferences = try? JSONDecoder().decode(PlayerPreferences.self, from: data), preferences.isValid else { return false }
            engine.applyPreferences(preferences)
            return true
        }
        if action == "settings-reset" {
            guard state.preferencesReady else { return false }
            engine.applyPreferences(PlayerPreferences())
            return true
        }
        if action == "media-info" {
            guard !state.idle else { return false }
            engine.requestMediaInfo(showWindow: false)
            return true
        }
        if action.hasPrefix("playlist-") || action.hasPrefix("history-") || action == "open-files" {
            return performLibraryAction(action, value)
        }
        guard !state.idle else { return false }
        switch action {
        case "select-audio", "select-subtitle":
            let type = action == "select-audio" ? "audio" : "sub"
            guard value == "no" || state.tracks.contains(where: { $0.type == type && String($0.id) == value }) else { return false }
            engine.command(["set", type == "audio" ? "aid" : "sid", value])
        case "speed":
            guard let speed = Double(value), speed.isFinite, (0.25...4.0).contains(speed) else { return false }
            engine.command(["set", "speed", value])
        case "audio-delay", "subtitle-delay":
            guard let seconds = Double(value), seconds.isFinite, abs(seconds) <= 1 else { return false }
            engine.command(["add", action == "audio-delay" ? "audio-delay" : "sub-delay", value])
        case "reset-audio-delay", "reset-subtitle-delay":
            engine.command(["set", action == "reset-audio-delay" ? "audio-delay" : "sub-delay", "0"])
        case "seek-relative":
            guard state.seekable, let seconds = Double(value), seconds.isFinite, abs(seconds) <= 60 else { return false }
            engine.command(["seek", value, "relative+exact"])
        case "subtitle-file":
            guard value.hasPrefix("/"), FileManager.default.isReadableFile(atPath: value) else { return false }
            engine.command(["sub-add", value, "select"])
        case "screenshot":
            guard value.hasPrefix("/"),
                  ["png", "jpg", "jpeg"].contains(URL(fileURLWithPath: value).pathExtension.lowercased()) else { return false }
            engine.command(["screenshot-to-file", value, "subtitles"])
        default: return false
        }
        return true
    }

    private func performLibraryAction(_ action: String, _ value: String) -> Bool {
        switch action {
        case "open-files", "playlist-append":
            guard let data = value.data(using: .utf8),
                  let paths = try? JSONDecoder().decode([String].self, from: data),
                  !paths.isEmpty, paths.count <= 500,
                  paths.allSatisfy({ $0.hasPrefix("/") && isReadableMedia(URL(fileURLWithPath: $0)) }) else { return false }
            openFiles(paths.map { URL(fileURLWithPath: $0) }, append: action == "playlist-append")
        case "playlist-play", "playlist-remove", "playlist-up", "playlist-down":
            guard let id = Int64(value), let i = state.playlist.firstIndex(where: { $0.id == id }) else { return false }
            if action == "playlist-up" && i == 0 { return false }
            if action == "playlist-down" && i == state.playlist.count - 1 { return false }
            engine.editPlaylist(action, id: id)
        case "playlist-next", "playlist-prev":
            guard !state.idle else { return false }
            engine.command([action, "weak"])
            engine.command(["set", "pause", "no"])
        case "playlist-loop":
            guard ["off", "file", "list"].contains(value) else { return false }
            engine.command(["set", "loop-file", value == "file" ? "inf" : "no"])
            engine.command(["set", "loop-playlist", value == "list" ? "inf" : "no"])
        case "history-open":
            guard state.history.contains(where: { $0.path == value }), isReadableMedia(URL(fileURLWithPath: value)) else { return false }
            open(URL(fileURLWithPath: value))
        case "history-clear": engine.clearHistory()
        default: return false
        }
        return true
    }

    private func rebuildLibraryMenus() {
        playlistItemsMenu.removeAllItems()
        for (i, entry) in state.playlist.enumerated() {
            let title = "\(i + 1). " + URL(fileURLWithPath: entry.path).lastPathComponent
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.state = entry.playing ? .on : .off
            let submenu = NSMenu(title: title)
            item.submenu = submenu
            playlistItemsMenu.addItem(item)
            _ = addFunctionalItem(submenu, "Play", "playlist-play", String(entry.id))
            if i > 0 { _ = addFunctionalItem(submenu, "Move Up", "playlist-up", String(entry.id)) }
            if i + 1 < state.playlist.count { _ = addFunctionalItem(submenu, "Move Down", "playlist-down", String(entry.id)) }
            _ = addFunctionalItem(submenu, "Remove", "playlist-remove", String(entry.id))
        }
        historyItemsMenu.removeAllItems()
        for entry in state.history {
            let seconds = Int(min(entry.position, 1_000_000_000))
            let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
            let suffix = entry.completed ? " (Finished)" : " (\(time))"
            _ = addFunctionalItem(historyItemsMenu, URL(fileURLWithPath: entry.path).lastPathComponent + suffix,
                                  "history-open", entry.path)
        }
    }

    @objc private func functionalMenuAction(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? [String: String],
              let action = payload["action"], let value = payload["value"] else { return }
        _ = performFunctionalAction(action, value)
    }

    private func addFunctionalItem(_ menu: NSMenu, _ title: String, _ action: String, _ value: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(functionalMenuAction(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = ["action": action, "value": value]
        menu.addItem(item)
        return item
    }

    private func rebuildTrackMenus() {
        for (type, menu, action) in [("audio", audioTracksMenu, "select-audio"), ("sub", subtitleTracksMenu, "select-subtitle")] {
            menu.removeAllItems()
            let tracks = state.idle ? [] : state.tracks.filter { $0.type == type }
            let off = addFunctionalItem(menu, "Disabled", action, "no")
            off.state = tracks.contains(where: { $0.selected }) ? .off : .on
            for track in tracks {
                let details = [track.title, track.language].filter { !$0.isEmpty }.joined(separator: " / ")
                let title = details.isEmpty ? "Track \(track.id)" : "Track \(track.id) - \(details)"
                let item = addFunctionalItem(menu, title, action, String(track.id))
                item.state = track.selected ? .on : .off
            }
        }
    }

    @objc private func openSubtitle() {
        guard !state.idle, let window = presentation.activeWindow, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ["srt", "ass", "ssa", "vtt", "sup"].compactMap { UTType(filenameExtension: $0) }
        panel.prompt = "Add Subtitle"
        openPanel = panel
        panel.beginSheetModal(for: window) { [weak self] response in
            self?.openPanel = nil
            if response == .OK, let url = panel.url { _ = self?.performFunctionalAction("subtitle-file", url.path) }
        }
    }

    @objc private func saveScreenshot() {
        guard !state.idle, let window = presentation.activeWindow, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        let settings = state.preferences
        panel.allowedContentTypes = settings.screenshotFormat == "jpg" ? [.jpeg] : [.png]
        panel.nameFieldStringValue = "Aniscr Screenshot." + settings.screenshotFormat
        if !settings.screenshotDirectory.isEmpty {
            var directory: ObjCBool = false
            if FileManager.default.fileExists(atPath: settings.screenshotDirectory, isDirectory: &directory), directory.boolValue {
                panel.directoryURL = URL(fileURLWithPath: settings.screenshotDirectory, isDirectory: true)
            }
        }
        activeDialog = panel
        panel.beginSheetModal(for: window) { [weak self] response in
            self?.activeDialog = nil
            if response == .OK, let url = panel.url { _ = self?.performFunctionalAction("screenshot", url.path) }
        }
    }

    @objc private func showPreferences() {
        guard state.preferencesReady, !terminating else { return }
        let settings = state.preferences
        let alert = NSAlert()
        alert.messageText = "Aniscr Settings"
        alert.informativeText = "Language preferences apply to new files. Subtitle styling applies to unstyled text."
        alert.addButton(withTitle: "Apply")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Restore Defaults")
        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        func addRow(_ title: String, _ control: NSView, _ row: Int) {
            let y = 268 - CGFloat(row) * 33
            let label = NSTextField(labelWithString: title)
            label.frame = NSRect(x: 0, y: y, width: 155, height: 23)
            control.frame = NSRect(x: 160, y: y, width: 335, height: 25)
            accessory.addSubview(label)
            accessory.addSubview(control)
        }
        let hardware = NSPopUpButton(frame: .zero, pullsDown: false)
        let modes = ["auto", "videotoolbox", "no"]
        hardware.addItems(withTitles: ["Automatic", "VideoToolbox", "Software Only"])
        hardware.selectItem(at: modes.firstIndex(of: settings.hardwareDecode) ?? 0)
        let audio = NSTextField(string: settings.audioLanguage)
        let subtitles = NSTextField(string: settings.subtitleLanguage)
        let font = NSTextField(string: settings.subtitleFont)
        let size = NSTextField(string: String(settings.subtitleSize))
        let bold = NSButton(checkboxWithTitle: "Bold text", target: nil, action: nil)
        bold.state = settings.subtitleBold ? .on : .off
        let format = NSPopUpButton(frame: .zero, pullsDown: false)
        format.addItems(withTitles: ["PNG", "JPEG"])
        format.selectItem(at: settings.screenshotFormat == "jpg" ? 1 : 0)
        let folder = NSTextField(string: settings.screenshotDirectory)
        folder.placeholderString = "Absolute folder path (optional)"
        addRow("Hardware decoding", hardware, 0)
        addRow("Audio languages", audio, 1)
        addRow("Subtitle languages", subtitles, 2)
        addRow("Subtitle font", font, 3)
        addRow("Subtitle size (12-100)", size, 4)
        addRow("Subtitle style", bold, 5)
        addRow("Screenshot format", format, 6)
        addRow("Screenshot folder", folder, 7)
        let help = NSTextField(labelWithString: "Language codes: auto or a priority list, e.g. eng,jpn.")
        help.frame = NSRect(x: 0, y: 0, width: 500, height: 20)
        accessory.addSubview(help)
        alert.accessoryView = accessory
        let response = alert.runModal()
        if response == .alertThirdButtonReturn {
            engine.applyPreferences(PlayerPreferences())
            return
        }
        guard response == .alertFirstButtonReturn else { return }
        var next = settings
        next.hardwareDecode = modes[max(0, hardware.indexOfSelectedItem)]
        next.audioLanguage = audio.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        next.subtitleLanguage = subtitles.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if next.audioLanguage.isEmpty { next.audioLanguage = "auto" }
        if next.subtitleLanguage.isEmpty { next.subtitleLanguage = "auto" }
        next.subtitleFont = font.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        next.subtitleSize = Int(size.stringValue) ?? 0
        next.subtitleBold = bold.state == .on
        next.screenshotFormat = format.indexOfSelectedItem == 1 ? "jpg" : "png"
        next.screenshotDirectory = NSString(string: folder.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)).expandingTildeInPath
        guard next.isValid else {
            let error = NSAlert()
            error.messageText = "Invalid Settings"
            error.informativeText = "Check the language codes, font, size and absolute screenshot folder path. No changes were saved."
            error.runModal()
            return
        }
        engine.applyPreferences(next)
    }

    @objc private func openMediaInformation() {
        guard !state.idle else { return }
        engine.requestMediaInfo(showWindow: true)
    }

    private func showMediaInformation(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Media Information"
        alert.informativeText = "Technical details from the active media engine."
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 360))
        scroll.hasVerticalScroller = true
        let view = NSTextView(frame: scroll.bounds)
        view.isEditable = false
        view.isSelectable = true
        view.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        view.string = text
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        scroll.documentView = view
        alert.accessoryView = scroll
        alert.addButton(withTitle: "Close")
        alert.runModal()
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(togglePause):
            item.title = state.paused || state.idle ? "Play" : "Pause"
            return !state.idle
        case #selector(functionalMenuAction(_:)):
            if let payload = item.representedObject as? [String: String], let action = payload["action"] {
                if action == "history-clear" { return !state.history.isEmpty }
                if action == "history-open" || action == "playlist-loop" { return true }
                if action == "playlist-next" || action == "playlist-prev" { return !state.idle && state.playlist.count > 1 }
                if action.hasPrefix("playlist-") { return !state.playlist.isEmpty }
            }
            return !state.idle
        case #selector(showPreferences):
            return state.preferencesReady
        case #selector(stop), #selector(openSubtitle), #selector(saveScreenshot), #selector(openMediaInformation):
            return !state.idle
        case #selector(toggleMute):
            item.title = state.muted ? "Unmute" : "Mute"
            return presentation.activeWindow != nil
        case #selector(toggleFullscreen):
            item.title = presentation.activeWindow?.styleMask.contains(.fullScreen) == true
                ? "Exit Full Screen" : "Enter Full Screen"
            return presentation.activeWindow != nil
        default:
            return presentation.activeWindow != nil
        }
    }

    private func installMenu() {
        let menu = NSMenu()
        NSApp.mainMenu = menu

        func section(_ title: String) -> NSMenu {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let submenu = NSMenu(title: title)
            menu.addItem(item)
            item.submenu = submenu
            return submenu
        }
        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String = "",
                 modifiers: NSEvent.ModifierFlags = .command, target: AnyObject? = nil) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target ?? self
        }

        let app = section("Aniscr")
        add(app, "About Aniscr", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), target: NSApp)
        app.addItem(.separator())
        add(app, "Settings…", #selector(showPreferences), ",")
        app.addItem(.separator())
        add(app, "Hide Aniscr", #selector(NSApplication.hide(_:)), "h", target: NSApp)
        app.addItem(.separator())
        add(app, "Quit Aniscr", #selector(NSApplication.terminate(_:)), "q", target: NSApp)

        let file = section("File")
        add(file, "Open File…", #selector(openFile), "o")
        add(file, "Media Information…", #selector(openMediaInformation), "i")
        add(file, "Export Playback Telemetry…", #selector(exportTelemetry))
        add(file, "Save Screenshot…", #selector(saveScreenshot), "s", modifiers: [.command, .shift])
        file.addItem(.separator())
        add(file, "Close Window", #selector(closeWindow), "w")

        let playback = section("Playback")
        add(playback, "Play", #selector(togglePause), "p")
        add(playback, "Stop", #selector(stop), ".")
        add(playback, "Mute", #selector(toggleMute), "m", modifiers: [.command, .shift])

        let speedItem = NSMenuItem(title: "Playback Speed", action: nil, keyEquivalent: "")
        let speedMenu = NSMenu(title: "Playback Speed")
        speedItem.submenu = speedMenu
        playback.addItem(speedItem)
        for (title, speed) in [("0.5x", "0.5"), ("0.75x", "0.75"), ("Normal", "1"), ("1.25x", "1.25"), ("1.5x", "1.5"), ("2x", "2")] {
            _ = addFunctionalItem(speedMenu, title, "speed", speed)
        }
        _ = addFunctionalItem(playback, "Seek Back 5 Seconds", "seek-relative", "-5")
        _ = addFunctionalItem(playback, "Seek Forward 5 Seconds", "seek-relative", "5")

        let audio = section("Audio")
        let audioItem = NSMenuItem(title: "Audio Track", action: nil, keyEquivalent: "")
        audioItem.submenu = audioTracksMenu
        audio.addItem(audioItem)
        _ = addFunctionalItem(audio, "Audio Delay +100 ms", "audio-delay", "0.1")
        _ = addFunctionalItem(audio, "Audio Delay -100 ms", "audio-delay", "-0.1")
        _ = addFunctionalItem(audio, "Reset Audio Delay", "reset-audio-delay")

        let subtitles = section("Subtitles")
        let subtitleItem = NSMenuItem(title: "Subtitle Track", action: nil, keyEquivalent: "")
        subtitleItem.submenu = subtitleTracksMenu
        subtitles.addItem(subtitleItem)
        add(subtitles, "Add Subtitle File…", #selector(openSubtitle))
        _ = addFunctionalItem(subtitles, "Subtitle Delay +100 ms", "subtitle-delay", "0.1")
        _ = addFunctionalItem(subtitles, "Subtitle Delay -100 ms", "subtitle-delay", "-0.1")
        _ = addFunctionalItem(subtitles, "Reset Subtitle Delay", "reset-subtitle-delay")
        rebuildTrackMenus()

        let playlist = section("Playlist")
        add(playlist, "Add Files…", #selector(appendFiles), "o", modifiers: [.command, .shift])
        _ = addFunctionalItem(playlist, "Previous", "playlist-prev")
        _ = addFunctionalItem(playlist, "Next", "playlist-next")
        let queueItem = NSMenuItem(title: "Queue", action: nil, keyEquivalent: "")
        queueItem.submenu = playlistItemsMenu
        playlist.addItem(queueItem)
        playlist.addItem(.separator())
        _ = addFunctionalItem(playlist, "Repeat Off", "playlist-loop", "off")
        _ = addFunctionalItem(playlist, "Repeat File", "playlist-loop", "file")
        _ = addFunctionalItem(playlist, "Repeat Playlist", "playlist-loop", "list")

        let history = section("History")
        let recent = NSMenuItem(title: "Recent Files", action: nil, keyEquivalent: "")
        recent.submenu = historyItemsMenu
        history.addItem(recent)
        _ = addFunctionalItem(history, "Clear History", "history-clear")
        rebuildLibraryMenus()

        let view = section("View")
        add(view, "Enter Full Screen", #selector(toggleFullscreen), "f", modifiers: [.command, .control])
    }
}
