import Foundation

struct PlaybackTrack: Equatable, Sendable {
    let id: Int64
    let type: String
    let title: String
    let language: String
    let selected: Bool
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
}

enum EngineEvent: Sendable {
    case state(PlaybackState)
    case loadStarted
    case droppedFile(URL)
    case functionalAction(String, String, String)
    case error(String)
    case fatal(String)
    case shutdown
}

/// The serial queue owns the libmpv handle and all borrowed event data.
final class MediaEngine: @unchecked Sendable {
    private enum Property: UInt64, CaseIterable {
        case windowID = 1, idle, paused, position, duration, seekable, volume, muted, forceWindow, droppedFiles, tracks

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

            self.installWakeup(on: handle)

            if let initialFile {
                self.loadFile(initialFile, on: handle)
            }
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

    private func loadFile(_ file: URL, on handle: OpaquePointer) {
        submit(["loadfile", file.path, "replace", "-1", "pause=no"], on: handle)
    }

    func command(_ arguments: [String]) {
        queue.async {
            guard let handle = self.handle, !self.closing else { return }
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
                state.displayWidth = nil
                state.displayHeight = nil
                post(.loadStarted)
            case MPV_EVENT_FILE_LOADED,
                 MPV_EVENT_VIDEO_RECONFIG:
                refreshVideoGeometry(on: handle)
            case MPV_EVENT_END_FILE:
                if let end = event.data?.assumingMemoryBound(to: mpv_event_end_file.self).pointee,
                   end.reason == MPV_END_FILE_REASON_ERROR {
                    post(.error("Could not play this file. \(Self.errorText(end.error))"))
                }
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
        case .position: state.position = number()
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
        for file in files {
            if file.hasPrefix("/") {
                post(.droppedFile(URL(fileURLWithPath: file)))
                return
            }
            if let url = URL(string: file), url.isFileURL {
                post(.droppedFile(url))
                return
            }
        }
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
        published = state
        post(.state(state))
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
