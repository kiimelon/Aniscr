import AppKit

final class ReportWindow: NSObject {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 650),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable],
                                  backing: .buffered, defer: false)
    private let field = NSTextView()
    private let pages = NSSegmentedControl(labels: ["Summary", "Comparison", "Gaps", "Bottlenecks", "Roadmap"],
                                           trackingMode: .selectOne, target: nil, action: nil)
    private var url: URL?

    override init() {
        super.init()
        window.title = "Aniscr Benchmark Report"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 650, height: 400)
        field.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        field.isEditable = false
        field.isHorizontallyResizable = true
        field.isVerticallyResizable = true
        field.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        field.textContainer?.widthTracksTextView = false
        field.textContainer?.containerSize = NSSize(width: 3000, height: CGFloat.greatestFiniteMagnitude)
        field.textContainerInset = NSSize(width: 15, height: 14)
        let scroll = NSScrollView()
        scroll.documentView = field
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        pages.target = self
        pages.action = #selector(update)
        let folder = NSButton(title: "Open Raw Evidence", target: self, action: #selector(openEvidence))
        let bar = NSStackView(views: [pages, folder])
        bar.spacing = 14
        let layout = NSStackView(views: [bar, scroll])
        layout.orientation = .vertical
        layout.alignment = .leading
        layout.spacing = 12
        layout.edgeInsets = NSEdgeInsets(top: 12, left: 13, bottom: 13, right: 13)
        layout.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        window.contentView = content
        content.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            layout.topAnchor.constraint(equalTo: content.topAnchor),
            layout.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            scroll.widthAnchor.constraint(equalTo: layout.widthAnchor, constant: -26),
        ])
    }

    func show(_ url: URL) {
        self.url = url
        pages.selectedSegment = 0
        update()
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openEvidence() {
        if let url { NSWorkspace.shared.open(url) }
    }

    @objc private func update() {
        guard let url else { return }
        let files = ["summary.json", "COMPARISON.md", "PERFORMANCE-GAPS.md",
                     "BOTTLENECK-ANALYSIS.md", "OPTIMIZATION-ROADMAP.md"]
        guard pages.selectedSegment >= 0 else { return }
        let filename = files[pages.selectedSegment]
        let target = url.appendingPathComponent(filename)
        if filename == "summary.json", let data = try? Data(contentsOf: target),
           let summary = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            field.string = summaryText(summary)
        } else {
            field.string = (try? String(contentsOf: target, encoding: .utf8)) ?? "Report unavailable."
        }
        field.scrollToBeginningOfDocument(nil)
    }

    private func summaryText(_ summary: [String: Any]) -> String {
        let status = summary["status"] as? String ?? "Unavailable"
        let counts = summary["standard"] as? [String: Int] ?? [:]
        let classes = summary["comparison_classes"] as? [String: Int] ?? [:]
        let reason = summary["reason"] as? String
        let rows = summary["comparison"] as? [[String: Any]] ?? []
        var lines = [
            "Aniscr Benchmark 2.0 · \(status)",
            "",
            "Run \(summary["run_id"] ?? "N/A")",
            "Standard rounds \(summary["standard_recorded"] ?? 0)/72  ·  \(counts["VALID", default: 0]) valid",
            "Samples \(summary["standard_samples"] ?? 0)/4320",
            "Comparable \(summary["comparable_metrics"] ?? 0)  ·  \(classes["ANISCR_ADVANTAGE", default: 0]) advantages  ·  \(classes["ANISCR_DISADVANTAGE", default: 0]) disadvantages",
            "Diagnostic candidates \(summary["candidates"] ?? 0)"
        ]
        if let reason { lines.append(reason) }
        lines += ["", "Media   Decode          Metric              Aniscr       IINA         Classification", ""]
        func fmt(_ value: Any?) -> String {
            guard let number = value as? Double else { return "N/A" }
            return String(format: "%.3f", number)
        }
        func pad(_ text: String, _ count: Int) -> String { text.padding(toLength: count, withPad: " ", startingAt: 0) }
        for row in rows.sorted(by: { sortKey($0) < sortKey($1) }) {
            let text = pad(row["media"] as? String ?? "", 8) + pad(row["mode"] as? String ?? "", 16)
                + pad(row["metric"] as? String ?? "", 20) + pad(fmt(row["Aniscr"]), 13)
                + pad(fmt(row["IINA"]), 13) + (row["classification"] as? String ?? "")
            lines.append(text)
        }
        return lines.joined(separator: "\n")
    }

    private func sortKey(_ row: [String: Any]) -> String {
        ["media", "mode", "metric"].map { row[$0] as? String ?? "" }.joined(separator: "/")
    }
}
