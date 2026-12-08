import AppKit

final class OSDPanel: NSPanel {
    private let metrics = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 335, height: 143),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        hasShadow = false
        backgroundColor = .clear
        level = .floating
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        let backdrop = NSView()
        backdrop.wantsLayer = true
        backdrop.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.76).cgColor
        backdrop.layer?.cornerRadius = 7
        contentView = backdrop
        metrics.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        metrics.textColor = .white
        metrics.maximumNumberOfLines = 9
        metrics.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(metrics)
        NSLayoutConstraint.activate([
            metrics.topAnchor.constraint(equalTo: backdrop.topAnchor, constant: 9),
            metrics.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor, constant: 10),
            metrics.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor, constant: -8)
        ])
    }

    func update(_ row: [String: Any]) {
        guard let rect = row["window"] as? [String: Double], let x = rect["x"], let y = rect["y"],
              let primary = NSScreen.screens.first else { orderOut(nil); return }
        func text(_ key: String) -> String {
            if let string = row[key] as? String { return string }
            if let number = row[key] as? NSNumber { return number.stringValue }
            return "N/A"
        }
        func number(_ key: String, _ units: String, scale: Double = 1) -> String {
            guard let value = row[key] as? Double else { return "N/A" }
            return String(format: "%.2f %@", value / scale, units)
        }
        let codec = text("video_codec").uppercased()
        let hw = text("hwdec_active") == "no" ? "Software" : text("hwdec_active")
        metrics.stringValue = [
            "\(text("player")) \(text("version"))   \(text("media_id")) · \(codec) · \(text("width_px"))×\(text("height_px"))",
            "Decode \(hw) · \(text("hardware_pixfmt"))",
            "Render \(text("renderer")) · \(number("render_time_ms", "ms"))",
            "CPU \(number("player_cpu_pct", "%"))   GPU N/A",
            "RSS \(number("player_rss_bytes", "MiB", scale: 1048576))   Footprint \(number("player_footprint_bytes", "MiB", scale: 1048576))",
            "Power N/A   Drops \(text("decoder_drops")) decode / \(text("vo_drops")) output",
            "A/V \(number("av_sync_s", "ms", scale: 0.001))   Position \(number("position_s", "s"))"
        ].joined(separator: "\n")
        let position = NSPoint(x: x + 12, y: primary.frame.maxY - y - frame.height - 16)
        setFrameOrigin(position)
        orderFrontRegardless()
    }
}
