import Foundation

enum MPVNode {
    /// Copy libmpv-owned data while the corresponding property or event is valid.
    static func value(_ node: mpv_node) -> Any? {
        switch node.format {
        case MPV_FORMAT_STRING:
            return node.u.string.map { String(cString: $0) }
        case MPV_FORMAT_FLAG:
            return node.u.flag != 0
        case MPV_FORMAT_INT64:
            return node.u.int64
        case MPV_FORMAT_DOUBLE:
            return node.u.double_.isFinite ? node.u.double_ : nil
        case MPV_FORMAT_NODE_ARRAY:
            guard let list = node.u.list?.pointee else { return nil }
            return (0..<Int(list.num)).map { value(list.values[$0]) ?? NSNull() }
        case MPV_FORMAT_NODE_MAP:
            guard let list = node.u.list?.pointee else { return nil }
            var result = [String: Any]()
            for index in 0..<Int(list.num) {
                if let key = list.keys[index] {
                    result[String(cString: key)] = value(list.values[index])
                }
            }
            return result
        default:
            return nil
        }
    }

    static func property(_ name: String, on handle: OpaquePointer) -> Any? {
        var node = mpv_node()
        guard mpv_get_property(handle, name, MPV_FORMAT_NODE, &node) >= 0 else { return nil }
        defer { mpv_free_node_contents(&node) }
        return value(node)
    }
}

struct Telemetry {
    private static let unavailable = "unavailable"
    private static let properties = [
        "engine_version": "mpv-version",
        "engine_ffmpeg_version": "ffmpeg-version",
        "idle": "idle-active",
        "paused": "pause",
        "seeking": "seeking",
        "position_s": "time-pos",
        "duration_s": "duration",
        "volume_pct": "volume",
        "muted": "mute",
        "fullscreen": "fullscreen",
        "hwdec_active": "hwdec-current",
        "hwdec_interop": "hwdec-interop",
        "video_output": "current-vo",
        "gpu_context": "current-gpu-context",
        "audio_output": "current-ao",
        "audio_codec": "audio-codec-name",
        "video_codec": "video-format",
        "video_decoder": "video-codec",
        "width_px": "width",
        "height_px": "height",
        "nominal_fps": "container-fps",
        "estimated_filter_fps": "estimated-vf-fps",
        "decoder_drops": "decoder-frame-drop-count",
        "output_drops": "frame-drop-count",
        "av_sync_s": "avsync",
        "video_pixfmt": "video-out-params/pixelformat",
        "hardware_pixfmt": "video-out-params/hw-pixelformat",
    ]

    func snapshot(handle: OpaquePointer) -> [String: Any] {
        var data = Self.properties.mapValues { MPVNode.property($0, on: handle) ?? Self.unavailable }
        data["schema_version"] = 1
        data["timestamp_utc"] = ISO8601DateFormatter().string(from: Date())
        data["monotonic_ns"] = DispatchTime.now().uptimeNanoseconds
        data["app_version"] = Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? Self.unavailable
        data["app_build"] = Bundle.main.infoDictionary?["CFBundleVersion"] ?? Self.unavailable
        data["engine_client_api_version"] = mpv_client_api_version()

        // macvk is a Vulkan-only context in the frozen engine. Use the active
        // context query, since gpu-api itself returns the requested option.
        data["gpu_api"] = (data["gpu_context"] as? String == "macvk") ? "vulkan" : Self.unavailable
        data["presented_fps"] = Self.unavailable

        // The VO survives stop and can retain the last file's timing history.
        let hasVideo = data["idle"] as? Bool == false && data["width_px"] is Int64
        let passes = hasVideo ? MPVNode.property("vo-passes", on: handle) as? [String: [[String: Any]]] : nil
        let fresh = passes?["fresh"]
        let availablePasses = passes?.mapValues { entries in
            entries.map { entry in
                var pass = entry
                for key in ["last", "avg", "peak"] where (pass[key] as? Int64 ?? 0) <= 0 {
                    pass[key] = Self.unavailable
                }
                return pass
            }
        }
        data["gpu_passes"] = availablePasses as Any? ?? Self.unavailable
        data["gpu_pass_last_sum_ms"] = Self.passTime(fresh, field: "last") as Any? ?? Self.unavailable
        data["gpu_pass_avg_sum_ms"] = Self.passTime(fresh, field: "avg") as Any? ?? Self.unavailable
        return data
    }

    func json(handle: OpaquePointer) throws -> Data {
        try JSONSerialization.data(withJSONObject: snapshot(handle: handle), options: [.prettyPrinted, .sortedKeys])
    }

    private static func passTime(_ passes: [[String: Any]]?, field: String) -> Double? {
        guard let passes, !passes.isEmpty else { return nil }
        let times = passes.compactMap { $0[field] as? Int64 }
        guard times.count == passes.count, times.allSatisfy({ $0 > 0 }) else { return nil }
        return times.reduce(0.0) { $0 + Double($1) } / 1_000_000
    }
}
