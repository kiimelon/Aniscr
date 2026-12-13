import Foundation

struct PlaybackTrack: Equatable, Sendable {
    let id: Int64
    let type: String
    let title: String
    let language: String
    let selected: Bool
}

struct PlaylistEntry: Equatable, Sendable {
    let id: Int64
    let path: String
    let playing: Bool
    let current: Bool
}

struct PlaybackHistoryEntry: Codable, Equatable, Sendable {
    let path: String
    var position: Double
    var duration: Double?
    var completed: Bool
    var updated: Date
}

struct PlayerPreferences: Codable, Equatable, Sendable {
    var hardwareDecode = "auto"
    var audioLanguage = "auto"
    var subtitleLanguage = "auto"
    var subtitleFont = "sans-serif"
    var subtitleSize = 38
    var subtitleBold = false
    var screenshotFormat = "png"
    var screenshotDirectory = ""

    var isValid: Bool {
        func language(_ value: String) -> Bool {
            value == "auto" || (value.count <= 128 && value.range(of: "^[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*(,[A-Za-z]{2,3}(-[A-Za-z0-9]{1,8})*)*$", options: .regularExpression) != nil)
        }
        return ["auto", "videotoolbox", "no"].contains(hardwareDecode) &&
            language(audioLanguage) && language(subtitleLanguage) &&
            !subtitleFont.isEmpty && subtitleFont.count <= 128 &&
            !subtitleFont.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
            (12...100).contains(subtitleSize) && ["png", "jpg"].contains(screenshotFormat) &&
            screenshotDirectory.count <= 4096 && !screenshotDirectory.contains("\0") &&
            (screenshotDirectory.isEmpty || screenshotDirectory.hasPrefix("/"))
    }

    var options: [(String, String)] {
        [("hwdec", hardwareDecode), ("alang", audioLanguage), ("slang", subtitleLanguage),
         ("sub-font", subtitleFont), ("sub-font-size", String(subtitleSize)),
         ("sub-bold", subtitleBold ? "yes" : "no"), ("screenshot-format", screenshotFormat)]
    }
}

struct PlaybackState: Equatable, Sendable {
    var windowID: Int64?
    var idle = true
    var paused = false
    var position: Double?
    var duration: Double?
    var seekable = false
    var volume = 100.0
    var muted = false
    var forceWindow = true
    var displayWidth: Int64?
    var displayHeight: Int64?
    var tracks: [PlaybackTrack] = []
    var playlist: [PlaylistEntry] = []
    var history: [PlaybackHistoryEntry] = []
    var preferences = PlayerPreferences()
    var preferencesReady = false
}

enum EngineEvent: Sendable {
    case state(PlaybackState)
    case loadStarted
    case droppedFiles([URL])
    case functionalAction(String, String, String)
    case mediaInfo(String)
    case error(String)
    case fatal(String)
    case shutdown
}

/// The serial queue owns the libmpv handle and all borrowed event data.
final class MediaEngine: @unchecked Sendable {
    private enum Property: UInt64, CaseIterable {
        case windowID = 1, idle, paused, position, duration, seekable, volume, muted, forceWindow, droppedFiles, tracks, playlist, videoGamma

        var observation: (String, mpv_format) {
            switch self {
            case .windowID: ("window-id", MPV_FORMAT_INT64)
            case .idle: ("idle-active", MPV_FORMAT_FLAG)
            case .paused: ("pause", MPV_FORMAT_FLAG)
            case .position: ("time-pos", MPV_FORMAT_DOUBLE)
            case .duration: ("duration", MPV_FORMAT_DOUBLE)
            case .seekable: ("seekable", MPV_FORMAT_FLAG)
            case .volume: ("volume", MPV_FORMAT_DOUBLE)
            case .muted: ("mute", MPV_FORMAT_FLAG)
            case .forceWindow: ("force-window", MPV_FORMAT_STRING)
            case .droppedFiles: ("dropped-files", MPV_FORMAT_NODE)
            case .tracks: ("track-list", MPV_FORMAT_NODE)
            case .playlist: ("playlist", MPV_FORMAT_NODE)
            case .videoGamma: ("video-params/gamma", MPV_FORMAT_STRING)
            }
        }
    }

    private final class WakeupSignal {
        let source: DispatchSourceUserDataAdd

        init(source: DispatchSourceUserDataAdd) {
            self.source = source
        }
    }

    private let queue = DispatchQueue(label: "studio.remio.aniscr.engine", qos: .userInitiated)
    private let receive: @MainActor @Sendable (EngineEvent) -> Void
    private let telemetry = Telemetry()
    private var handle: OpaquePointer?
    private var wakeups: WakeupSignal?
    private var state = PlaybackState()
    private var published = PlaybackState()
    private var positionUpdatePending = false
    private var lastDropTimestamp: Int64?
    private var benchmarkSocket: String?
    private var closing = false
    private var preferencesURL: URL?
    private var loadedPreferences = false
    private var playbackErrorSequence = 0
    private var mediaInfoSequence = 0
    private var historyURL: URL?
    private var activeHistory: PlaybackHistoryEntry?
    private var resumeTarget: Double?
    private var lastHistoryWrite: TimeInterval = 0
    private var historyDirty = false
    private var videoGamma: String?
    private var hdrDisplayAvailable = false
    private var appliedColorspaceHint = "auto"

    // Keep policy and mpv writes on the engine queue. Do not poll the renderer.
    func setHDRDisplayAvailable(_ available: Bool) {
        queue.async {
            guard !self.closing else { return }
            self.hdrDisplayAvailable = available
            if let handle = self.handle { self.updateHDRPolicy(on: handle) }
        }
    }

    private func refreshHDRGamma(on handle: OpaquePointer) {
        if let value = mpv_get_property_string(handle, "video-params/gamma") {
            videoGamma = String(cString: value)
            mpv_free(value)
        } else {
            videoGamma = nil
        }
    }

    private func updateHDRPolicy(on handle: OpaquePointer) {
        let hdr = !state.idle && (videoGamma == "pq" || videoGamma == "hlg")
        let desired = hdr ? (hdrDisplayAvailable ? "yes" : "no") : "auto"
        guard desired != appliedColorspaceHint else { return }
        let result = mpv_set_property_string(handle, "target-colorspace-hint", desired)
        if result >= 0 {
            appliedColorspaceHint = desired
        } else {
            NSLog("COLOR-OPT-001: colorspace hint %@ rejected: %@", desired, Self.errorText(result))
        }
    }

    init(receive: @escaping @MainActor @Sendable (EngineEvent) -> Void) {
        self.receive = receive
    }

    func start(benchmarkSocket: String?, initialFile: URL?) {
        queue.async {
            guard !self.closing, self.handle == nil else { return }
            guard let handle = mpv_create() else {
                self.post(.fatal("The media engine could not be created."))
                return
            }
            self.handle = handle
            self.benchmarkSocket = benchmarkSocket
            var options = [
                ("config", "no"), ("idle", "yes"), ("force-window", "immediate"),
                ("vo", "gpu-next"), ("gpu-api", "vulkan"), ("gpu-context", "macvk"),
                ("hwdec", "auto"), ("ao", "coreaudio"), ("volume-max", "100"),
                // BENCH2-002: reduce software decoding frame-buffer residency.
                ("vd-lavc-threads", "8"),
                // Frozen LuaJIT cannot run its built-ins under the signed app's hardened runtime.
                ("osc", "no"), ("load-scripts", "no"), ("input-default-bindings", "no"),
                ("load-stats-overlay", "no"), ("load-console", "no"), ("load-commands", "no"),
                ("load-auto-profiles", "no"), ("load-select", "no"),
                ("load-context-menu", "no"), ("load-positioning", "no"),
                ("input-builtin-drag-and-drop", "no"), ("ytdl", "no"),
                ("cursor-autohide", "no"), ("auto-window-resize", "yes"),
                ("autofit-larger", "85%x85%"),
                ("border", "no"),
                ("title", "Aniscr"),
            ]
            self.configurePreferences()
            // Preserve the existing engine defaults unless preferences were explicitly saved.
            if let url = self.preferencesURL, FileManager.default.fileExists(atPath: url.path), self.loadedPreferences {
                options.removeAll { $0.0 == "hwdec" }
                options.append(contentsOf: self.state.preferences.options)
            }
            if let benchmarkSocket {
                options.append(("input-ipc-server", benchmarkSocket))
            }
            for (name, value) in options {
                let result = mpv_set_option_string(handle, name, value)
                guard result >= 0 else {
                    self.post(.fatal("The media engine rejected \(name): \(Self.errorText(result))."))
                    return
                }
            }
            let result = mpv_initialize(handle)
            guard result >= 0 else {
                self.post(.fatal("The media engine could not start: \(Self.errorText(result))."))
                return
            }

            for property in Property.allCases {
                let (name, format) = property.observation
                let result = mpv_observe_property(handle, property.rawValue, name, format)
                guard result >= 0 else {
                    self.post(.fatal("The media engine could not observe \(name): \(Self.errorText(result))."))
                    return
                }
            }

            self.configureHistory()
            self.state.preferencesReady = true
            self.publishPreferences(on: handle, result: "ready")
            self.installWakeup(on: handle)

            if let initialFile {
                self.loadFile(initialFile, on: handle)
            }
        }
    }

    private func configurePreferences() {
        let directory: URL
        if benchmarkSocket != nil {
            guard let path = ProcessInfo.processInfo.environment["ANISCR_F3_SETTINGS_DIR"], path.hasPrefix("/") else { return }
            directory = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
            directory = support.appendingPathComponent("studio.remio.aniscr", isDirectory: true)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let url = directory.appendingPathComponent("preferences-v1.json")
            preferencesURL = url
            if FileManager.default.fileExists(atPath: url.path) {
                let value = try JSONDecoder().decode(PlayerPreferences.self, from: Data(contentsOf: url))
                guard value.isValid else { throw CocoaError(.fileReadCorruptFile) }
                state.preferences = value
                loadedPreferences = true
            }
        } catch {
            post(.error("Preferences could not be read. Defaults are in use. \(error.localizedDescription)"))
        }
    }

    func applyPreferences(_ value: PlayerPreferences) {
        queue.async {
            guard let handle = self.handle, !self.closing, value.isValid else { return }
            guard let url = self.preferencesURL else {
                self.publishPreferences(on: handle, result: "error")
                self.post(.error("Preferences storage is unavailable."))
                return
            }
            // Save actual option strings before changes so a failed transaction can be rolled back.
            var changed: [(String, String)] = []
            do {
                for (name, desired) in value.options {
                    let property = "options/" + name
                    guard let old = mpv_get_property_string(handle, property) else {
                        throw NSError(domain: "AniscrPreferences", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not read \(name)."])
                    }
                    let previous = String(cString: old)
                    mpv_free(old)
                    if previous == desired { continue }
                    let result = mpv_set_property_string(handle, property, desired)
                    guard result >= 0 else {
                        throw NSError(domain: "AniscrPreferences", code: Int(result), userInfo: [NSLocalizedDescriptionKey: "\(name): \(Self.errorText(result))"])
                    }
                    changed.append((property, previous))
                }
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                try encoder.encode(value).write(to: url, options: .atomic)
                self.state.preferences = value
                self.loadedPreferences = true
                self.publishPreferences(on: handle, result: "applied")
                self.publishChanges()
            } catch {
                var rollbackOK = true
                for (property, previous) in changed.reversed() {
                    if mpv_set_property_string(handle, property, previous) < 0 { rollbackOK = false }
                }
                self.publishPreferences(on: handle, result: rollbackOK ? "error" : "rollback-error")
                self.post(.error("Preferences were not saved. \(error.localizedDescription)" + (rollbackOK ? "" : " Restart Aniscr to restore saved settings.")))
            }
        }
    }

    private func publishPreferences(on handle: OpaquePointer, result: String) {
        guard benchmarkSocket != nil,
              let data = try? JSONEncoder().encode(state.preferences),
              let values = try? JSONSerialization.jsonObject(with: data) else { return }
        setBenchmarkValue(["preferences": values, "result": result, "storage_available": preferencesURL != nil],
                          property: "user-data/aniscr/preferences", on: handle)
    }

    func requestMediaInfo(showWindow: Bool) {
        queue.async {
            guard let handle = self.handle, !self.closing, !self.state.idle else { return }
            let names = ["path", "media-title", "file-format", "file-size", "duration", "video-codec",
                         "video-params", "audio-codec-name", "audio-params", "track-list",
                         "hwdec-current", "hwdec", "current-vo", "current-ao", "container-fps", "metadata"]
            var values: [String: Any] = [:]
            for name in names { values[name] = MPVNode.property(name, on: handle) ?? NSNull() }
            // Use the same data for the native information window and diagnostic observation.
            guard JSONSerialization.isValidJSONObject(values),
                  let data = try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys]) else {
                self.post(.error("Media information is unavailable.")); return
            }
            self.mediaInfoSequence += 1
            if self.benchmarkSocket != nil {
                self.setBenchmarkValue(["sequence": self.mediaInfoSequence, "media": values], property: "user-data/aniscr/media-info", on: handle)
            }
            if showWindow { self.post(.mediaInfo(String(decoding: data, as: UTF8.self))) }
        }
    }

    private func installWakeup(on handle: OpaquePointer) {
        let source = DispatchSource.makeUserDataAddSource(queue: queue)
        let signal = WakeupSignal(source: source)
        wakeups = signal
        source.setEventHandler { [weak self] in self?.drainEvents() }
        source.activate()
        mpv_set_wakeup_callback(handle, { context in
            guard let context else { return }
            let signal = Unmanaged<WakeupSignal>.fromOpaque(context).takeUnretainedValue()
            signal.source.add(data: 1)
        }, Unmanaged.passUnretained(signal).toOpaque())
        source.add(data: 1)
    }

    func open(_ file: URL) {
        queue.async {
            guard let handle = self.handle, !self.closing else { return }
            self.loadFile(file, on: handle)
        }
    }

    func openFiles(_ files: [URL], append: Bool) {
        queue.async {
            guard let handle = self.handle, !self.closing, !files.isEmpty else { return }
            if !append { self.captureHistory(on: handle) }
            for (index, file) in files.enumerated() {
                let mode = index == 0 ? (append ? "append-play" : "replace") : "append"
                let args = mode == "append" ? ["loadfile", file.path, mode] :
                    ["loadfile", file.path, mode, "-1", "pause=no"]
                self.submit(args, on: handle)
            }
        }
    }

    func editPlaylist(_ action: String, id: Int64) {
        queue.async {
            guard let handle = self.handle, !self.closing else { return }
            self.readPlaylist(MPVNode.property("playlist", on: handle))
            guard let i = self.state.playlist.firstIndex(where: { $0.id == id }) else { return }
            if action == "playlist-play" || (action == "playlist-remove" && self.state.playlist[i].playing) {
                self.captureHistory(on: handle)
            }
            switch action {
            case "playlist-play":
                self.submit(["playlist-play-index", String(i)], on: handle)
                self.submit(["set", "pause", "no"], on: handle)
            case "playlist-remove": self.submit(["playlist-remove", String(i)], on: handle)
            case "playlist-up" where i > 0:
                self.submit(["playlist-move", String(i), String(i - 1)], on: handle)
            case "playlist-down" where i + 1 < self.state.playlist.count:
                // Move the following item before this one, including the last pair.
                self.submit(["playlist-move", String(i + 1), String(i)], on: handle)
            default: break
            }
        }
    }

    func clearHistory() {
        queue.async {
            guard !self.closing else { return }
            self.activeHistory = nil
            self.resumeTarget = nil
            self.state.history = []
            self.historyDirty = true
            self.flushHistory(force: true)
            self.publishChanges()
        }
    }

    private func configureHistory() {
        let directory: URL
        if benchmarkSocket != nil {
            // Diagnostic sessions must not read or overwrite the user's history.
            guard let path = ProcessInfo.processInfo.environment["ANISCR_F2_HISTORY_DIR"],
                  path.hasPrefix("/") else { return }
            directory = URL(fileURLWithPath: path, isDirectory: true)
        } else {
            guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return }
            directory = support.appendingPathComponent("studio.remio.aniscr", isDirectory: true)
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            let url = directory.appendingPathComponent("playback-history.json")
            if FileManager.default.fileExists(atPath: url.path) {
                let entries = try JSONDecoder().decode([PlaybackHistoryEntry].self, from: Data(contentsOf: url))
                state.history = Array(entries.filter { $0.path.hasPrefix("/") && $0.position.isFinite && $0.position >= 0 }.prefix(100))
            }
            historyURL = url
        } catch {
            post(.error("Playback history could not be opened. \(error.localizedDescription)"))
        }
    }

    private func beginHistory(on handle: OpaquePointer) {
        guard historyURL != nil, let path = MPVNode.property("path", on: handle) as? String,
              path.hasPrefix("/") else { return }
        let key = URL(fileURLWithPath: path).standardizedFileURL.path
        let previous = state.history.first { $0.path == key }
        let duration = (MPVNode.property("duration", on: handle) as? Double).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        let saved = previous?.position ?? 0
        let resume = previous?.completed == false && saved >= 2 &&
            (duration.map { saved < $0 - 2 } ?? false) && (MPVNode.property("seekable", on: handle) as? Bool == true)
        activeHistory = PlaybackHistoryEntry(path: key, position: resume ? saved : 0,
                                             duration: duration, completed: false, updated: Date())
        resumeTarget = resume ? saved : nil
        if resume {
            submit(["seek", String(saved), "absolute+exact"], on: handle)
        }
        commitHistory(force: true)
    }

    private func updateHistoryPosition(_ position: Double?) {
        guard var entry = activeHistory, let position, position.isFinite, position >= 0 else { return }
        if let target = resumeTarget {
            guard abs(position - target) <= 2 else { return }
            resumeTarget = nil
        }
        entry.position = position
        if let duration = state.duration, duration.isFinite, duration > 0 { entry.duration = duration }
        activeHistory = entry
        if ProcessInfo.processInfo.systemUptime - lastHistoryWrite >= 5 {
            commitHistory(force: true)
        }
    }

    private func commitHistory(force: Bool, completed: Bool = false) {
        guard var entry = activeHistory else { return }
        entry.updated = Date()
        if completed { entry.position = 0; entry.completed = true }
        state.history.removeAll { $0.path == entry.path }
        state.history.insert(entry, at: 0)
        if state.history.count > 100 { state.history.removeLast(state.history.count - 100) }
        historyDirty = true
        flushHistory(force: force)
    }

    private func flushHistory(force: Bool) {
        guard historyDirty, let url = historyURL,
              force || ProcessInfo.processInfo.systemUptime - lastHistoryWrite >= 5 else { return }
        lastHistoryWrite = ProcessInfo.processInfo.systemUptime
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(state.history).write(to: url, options: .atomic)
            historyDirty = false
        } catch {
            post(.error("Playback history could not be saved. \(error.localizedDescription)"))
        }
    }

    private func captureHistory(on handle: OpaquePointer) {
        guard let entry = activeHistory, let path = MPVNode.property("path", on: handle) as? String,
              URL(fileURLWithPath: path).standardizedFileURL.path == entry.path else { return }
        updateHistoryPosition(MPVNode.property("time-pos", on: handle) as? Double)
        commitHistory(force: true)
    }

    private func loadFile(_ file: URL, on handle: OpaquePointer) {
        captureHistory(on: handle)
        submit(["loadfile", file.path, "replace", "-1", "pause=no"], on: handle)
    }

    func command(_ arguments: [String]) {
        queue.async {
            guard let handle = self.handle, !self.closing else { return }
            if let action = arguments.first, ["stop", "playlist-next", "playlist-prev"].contains(action) {
                self.captureHistory(on: handle)
            }
            self.submit(arguments, on: handle)
        }
    }

    func exportTelemetry(to url: URL) {
        queue.async {
            guard let handle = self.handle, !self.closing else { return }
            do {
                let data = try self.telemetry.json(handle: handle)
                try data.write(to: url, options: .atomic)
            } catch {
                self.post(.error("The playback report could not be saved. \(error.localizedDescription)"))
            }
        }
    }

    func setBenchmarkPresentation(windowNumber: Int?, fullscreen: Bool) {
        queue.async {
            guard let handle = self.handle, !self.closing, self.benchmarkSocket != nil else { return }
            self.setBenchmarkValue(
                ["window_attached": windowNumber != nil, "window_number": windowNumber as Any? ?? NSNull(), "fullscreen": fullscreen],
                property: "user-data/aniscr/presentation", on: handle
            )
        }
    }

    func shutdown(finished: @escaping @MainActor @Sendable () -> Void) {
        queue.async {
            self.closing = true
            if let handle = self.handle {
                // Query only the active file; do not attribute the next file's position to it.
                self.captureHistory(on: handle)
                self.commitHistory(force: true)
                self.flushHistory(force: true)
                // Clearing the callback under libmpv's wakeup lock fences the source lifetime.
                mpv_set_wakeup_callback(handle, nil, nil)
                self.wakeups?.source.cancel()
                self.wakeups = nil
                self.handle = nil
                // macvk calls DispatchQueue.main.sync during teardown.
                mpv_terminate_destroy(handle)
            }
            if let socket = self.benchmarkSocket {
                // mpv leaves the filesystem socket behind on normal exit.
                var metadata = stat()
                if lstat(socket, &metadata) == 0,
                   metadata.st_mode & S_IFMT == S_IFSOCK, metadata.st_uid == getuid() {
                    _ = unlink(socket)
                }
            }
            DispatchQueue.main.async { finished() }
        }
    }

    private func submit(_ arguments: [String], on handle: OpaquePointer) {
        let storage = arguments.map { strdup($0) }
        defer { storage.forEach { free($0) } }
        var vector = storage.map { $0.map { UnsafePointer($0) } }
        vector.append(nil)
        let result = vector.withUnsafeMutableBufferPointer {
            mpv_command_async(handle, 0, $0.baseAddress)
        }
        if result < 0 {
            post(.error(Self.errorText(result)))
        }
    }

    private func refreshVideoGeometry(
        on handle: OpaquePointer
    ) {
        guard benchmarkSocket == nil else { return }

        var node = mpv_node()

        guard mpv_get_property(
            handle,
            "video-out-params",
            MPV_FORMAT_NODE,
            &node
        ) >= 0 else { return }

        defer { mpv_free_node_contents(&node) }

        guard let params = MPVNode.value(node)
                as? [String: Any],
              let width = params["dw"] as? Int64,
              let height = params["dh"] as? Int64,
              width > 0, height > 0
        else { return }

        state.displayWidth = width
        state.displayHeight = height
    }

    private func drainEvents() {
        guard let handle, !closing else { return }
        while let event = mpv_wait_event(handle, 0)?.pointee, event.event_id != MPV_EVENT_NONE {
            switch event.event_id {
            case MPV_EVENT_PROPERTY_CHANGE:
                readChange(event)
            case MPV_EVENT_START_FILE:
                commitHistory(force: true)
                activeHistory = nil
                resumeTarget = nil
                state.position = nil
                state.duration = nil
                state.displayWidth = nil
                state.displayHeight = nil
                videoGamma = nil
                post(.loadStarted)
            case MPV_EVENT_FILE_LOADED:
                refreshVideoGeometry(on: handle)
                refreshHDRGamma(on: handle)
                beginHistory(on: handle)
            case MPV_EVENT_VIDEO_RECONFIG:
                refreshVideoGeometry(on: handle)
                refreshHDRGamma(on: handle)
            case MPV_EVENT_END_FILE:
                if let end = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee {
                    commitHistory(force: true, completed: end.reason == MPV_END_FILE_REASON_EOF)
                    if end.reason == MPV_END_FILE_REASON_ERROR {
                        let message = "Could not play this file. \(Self.errorText(end.error))"
                        playbackErrorSequence += 1
                        if benchmarkSocket != nil {
                            setBenchmarkValue(["sequence": playbackErrorSequence, "message": message, "code": Int(end.error)],
                                              property: "user-data/aniscr/playback-error", on: handle)
                        }
                        post(.error(message))
                    }
                } else { commitHistory(force: true) }
                activeHistory = nil
                resumeTarget = nil
            case MPV_EVENT_COMMAND_REPLY where event.error < 0:
                post(.error(Self.errorText(event.error)))
            case MPV_EVENT_CLIENT_MESSAGE:
                handleClientMessage(event, on: handle)
            case MPV_EVENT_QUEUE_OVERFLOW:
                recoverState(on: handle)
            case MPV_EVENT_SHUTDOWN:
                post(.shutdown)
                return
            default:
                break
            }
        }
        updateHDRPolicy(on: handle)
        publishChanges()
    }

    private func readChange(_ event: mpv_event) {
        guard let property = Property(rawValue: event.reply_userdata),
              let value = event.data?.assumingMemoryBound(to: mpv_event_property.self).pointee else { return }
        read(property, data: value.data)
    }

    private func read(_ property: Property, data: UnsafeMutableRawPointer?) {
        func flag(_ defaultValue: Bool) -> Bool {
            data.map { $0.load(as: Int32.self) != 0 } ?? defaultValue
        }
        func number() -> Double? {
            guard let value = data?.load(as: Double.self), value.isFinite else { return nil }
            return value
        }
        switch property {
        case .windowID: state.windowID = data?.load(as: Int64.self)
        case .idle:
            state.idle = flag(true)
            if state.idle {
                state.displayWidth = nil
                state.displayHeight = nil
            }
        case .paused: state.paused = flag(false)
        case .position:
            state.position = number()
            updateHistoryPosition(state.position)
        case .duration: state.duration = number()
        case .seekable: state.seekable = flag(false)
        case .volume: state.volume = number() ?? state.volume
        case .muted: state.muted = flag(false)
        case .forceWindow:
            if let value = data?.load(as: UnsafePointer<CChar>?.self) {
                state.forceWindow = String(cString: value) != "no"
            }
        case .droppedFiles:
            if let data {
                handleDrop(MPVNode.value(data.load(as: mpv_node.self)))
            }
        case .tracks:
            if let data {
                readTracks(MPVNode.value(data.load(as: mpv_node.self)))
            } else {
                readTracks(nil)
            }
        case .playlist:
            if let data { readPlaylist(MPVNode.value(data.load(as: mpv_node.self))) } else { readPlaylist(nil) }
        case .videoGamma:
            if let value = data?.load(as: UnsafePointer<CChar>?.self) {
                videoGamma = String(cString: value)
            } else {
                videoGamma = nil
            }
        }
    }

    private func readPlaylist(_ value: Any?) {
        state.playlist = (value as? [[String: Any]] ?? []).compactMap { entry in
            guard let id = entry["id"] as? Int64, let path = entry["filename"] as? String else { return nil }
            return PlaylistEntry(id: id, path: path, playing: entry["playing"] as? Bool ?? false,
                                 current: entry["current"] as? Bool ?? false)
        }
    }

    private func readTracks(_ value: Any?) {
        let entries = value as? [[String: Any]] ?? []
        state.tracks = entries.compactMap { entry in
            guard let id = entry["id"] as? Int64,
                  let type = entry["type"] as? String,
                  type == "audio" || type == "sub" else { return nil }
            return PlaybackTrack(id: id, type: type,
                                 title: entry["title"] as? String ?? "",
                                 language: entry["lang"] as? String ?? "",
                                 selected: entry["selected"] as? Bool ?? false)
        }
    }

    private func recoverState(on handle: OpaquePointer) {
        for property in Property.allCases {
            let (name, _) = property.observation
            var value = mpv_node()
            if mpv_get_property(handle, name, MPV_FORMAT_NODE, &value) >= 0 {
                defer { mpv_free_node_contents(&value) }
                if property == .droppedFiles {
                    handleDrop(MPVNode.value(value))
                } else if property == .tracks {
                    readTracks(MPVNode.value(value))
                } else if property == .playlist {
                    readPlaylist(MPVNode.value(value))
                } else if value.format == property.observation.1 {
                    withUnsafeMutablePointer(to: &value.u) {
                        read(property, data: UnsafeMutableRawPointer($0))
                    }
                }
            } else {
                read(property, data: nil)
            }
        }
    }

    private func handleDrop(_ value: Any?) {
        guard let drop = value as? [String: Any],
              let timestamp = drop["time"] as? Int64, timestamp != lastDropTimestamp,
              let files = drop["files"] as? [String] else { return }
        lastDropTimestamp = timestamp
        let urls = files.compactMap { file -> URL? in
            if file.hasPrefix("/") { return URL(fileURLWithPath: file) }
            if let url = URL(string: file), url.isFileURL { return url }
            return nil
        }
        if !urls.isEmpty { post(.droppedFiles(urls)) }
    }

    private func publishChanges() {
        var withoutPosition = state
        withoutPosition.position = published.position
        if withoutPosition != published || (state.position == nil && published.position != nil) {
            publishState()
        } else if state != published && !positionUpdatePending {
            positionUpdatePending = true
            queue.asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
                guard let self else { return }
                self.positionUpdatePending = false
                guard !self.closing, self.state != self.published else { return }
                self.publishState()
            }
        }
    }

    private func publishState() {
        let libraryChanged = state.playlist != published.playlist || state.history != published.history
        published = state
        post(.state(state))
        if libraryChanged, benchmarkSocket != nil, let handle {
            setBenchmarkValue([
                "playlist": state.playlist.map { ["id": $0.id, "path": $0.path, "playing": $0.playing] as [String: Any] },
                "history": state.history.map { ["path": $0.path, "position": $0.position, "completed": $0.completed] as [String: Any] }
            ], property: "user-data/aniscr/library", on: handle)
        }
    }

    private func handleClientMessage(_ event: mpv_event, on handle: OpaquePointer) {
        guard benchmarkSocket != nil,
              let message = event.data?.assumingMemoryBound(to: mpv_event_client_message.self).pointee,
              message.num_args >= 2, let args = message.args, let name = args[0],
              let requestID = args[1] else { return }
        if String(cString: name) == "aniscr-functional", message.num_args == 4,
           let action = args[2], let value = args[3] {
            post(.functionalAction(String(cString: requestID), String(cString: action), String(cString: value)))
            return
        }
        guard String(cString: name) == "aniscr-snapshot", message.num_args == 2 else { return }
        setBenchmarkValue(
            ["request_id": String(cString: requestID), "snapshot": telemetry.snapshot(handle: handle)],
            property: "user-data/aniscr/telemetry", on: handle
        )
    }

    func acknowledgeFunctionalAction(_ requestID: String, accepted: Bool) {
        queue.async {
            guard let handle = self.handle, !self.closing, self.benchmarkSocket != nil else { return }
            self.setBenchmarkValue(["request_id": requestID, "dispatched": accepted],
                                   property: "user-data/aniscr/functional", on: handle)
        }
    }

    private func setBenchmarkValue(_ value: [String: Any], property: String, on handle: OpaquePointer) {
        do {
            let json = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
            // Store encoded JSON as a string so IPC clients can observe one atomic property.
            let result = mpv_set_property_string(handle, property, String(decoding: json, as: UTF8.self))
            if result < 0 { post(.error(Self.errorText(result))) }
        } catch {
            post(.error(error.localizedDescription))
        }
    }

    private func post(_ event: EngineEvent) {
        DispatchQueue.main.async { [receive] in receive(event) }
    }

    private static func errorText(_ code: Int32) -> String {
        String(cString: mpv_error_string(code))
    }
}
