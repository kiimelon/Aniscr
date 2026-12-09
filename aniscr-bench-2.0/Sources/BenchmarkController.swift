import AppKit

final class BenchmarkController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 454),
                                  styleMask: [.titled, .closable, .miniaturizable], backing: .buffered,
                                  defer: false)
    private let title = NSTextField(labelWithString: "Aniscr Benchmark")
    private let status = NSTextField(labelWithString: "Ready")
    private let progress = NSProgressIndicator()
    private let video = NSStackView()
    private let bottom = NSStackView()
    private let reportWindow = ReportWindow()
    private var startButton: NSButton!
    private var stopButton: NSButton!
    private var reportButton: NSButton!
    private var previewButtons: [NSButton] = []
    private var osdButton: NSButton!
    private var overlays: [String: OSDPanel] = [:]
    private var worker: Process?
    private var input = Data()
    private var finishedMessage = false
    private var quitting = false
    private var activeMode: String?
    private var runURL: URL?
    private var latestReport: URL?
    private var latestRows: [String: [String: Any]] = [:]
    private var workspace: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Projects/Aniscr", isDirectory: true)
    }
    private var output: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Aniscr Benchmark/Runs", isDirectory: true)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.appearance = NSAppearance(named: .darkAqua)
        installMenu()
        buildInterface()
        showLatestReportOnDisk()
        if let primary = NSScreen.screens.first {
            let frame = primary.visibleFrame
            window.setFrameOrigin(NSPoint(x: frame.midX - window.frame.width / 2,
                                          y: frame.midY - window.frame.height / 2))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func installMenu() {
        let menu = NSMenu()
        let app = NSMenuItem()
        menu.addItem(app)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Aniscr Benchmark", action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")
        app.submenu = appMenu
        NSApp.mainMenu = menu
    }

    private func buildInterface() {
        window.title = "Aniscr Benchmark 2.0"
        window.delegate = self
        window.isReleasedWhenClosed = false
        let content = NSView()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(calibratedWhite: 0.085, alpha: 1).cgColor
        window.contentView = content

        title.font = .systemFont(ofSize: 23, weight: .semibold)
        title.textColor = .labelColor
        let version = NSTextField(labelWithString: "2.0 (1)")
        version.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        version.textColor = .secondaryLabelColor
        let header = NSStackView(views: [title, version])
        header.alignment = .firstBaseline
        header.spacing = 10

        video.spacing = 3
        video.distribution = .fillEqually
        video.addArrangedSubview(playerTile("Aniscr"))
        video.addArrangedSubview(playerTile("IINA"))

        startButton = button("Start Benchmark", #selector(start))
        startButton.bezelColor = .controlAccentColor
        startButton.keyEquivalent = "\r"
        stopButton = button("Stop", #selector(stop))
        previewButtons = [button("Aniscr Only", #selector(aniscrOnly)), button("IINA Only", #selector(iinaOnly)),
                          button("Live Compare", #selector(live))]
        reportButton = button("View Report", #selector(viewReport))
        osdButton = NSButton(checkboxWithTitle: "OSD", target: self, action: #selector(toggleOSD))
        osdButton.state = .on
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for item in [startButton!, stopButton!] + previewButtons + [spacer, osdButton!, reportButton!] {
            bottom.addArrangedSubview(item)
        }
        bottom.spacing = 9

        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 72
        progress.controlSize = .small
        status.maximumNumberOfLines = 2
        status.textColor = .secondaryLabelColor
        status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        status.lineBreakMode = .byTruncatingTail
        let footer = NSStackView(views: [progress, status])
        footer.orientation = .vertical
        footer.alignment = .leading
        footer.spacing = 5

        let layout = NSStackView(views: [header, video, bottom, footer])
        layout.orientation = .vertical
        layout.alignment = .leading
        layout.spacing = 12
        layout.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            layout.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -15),
            layout.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 17),
            layout.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -17),
            video.widthAnchor.constraint(equalTo: layout.widthAnchor),
            bottom.widthAnchor.constraint(equalTo: layout.widthAnchor),
            footer.widthAnchor.constraint(equalTo: layout.widthAnchor),
            status.widthAnchor.constraint(equalTo: footer.widthAnchor),
            progress.widthAnchor.constraint(equalTo: footer.widthAnchor)
        ])
        updateButtons()
    }

    private func playerTile(_ text: String) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor(calibratedWhite: 0.015, alpha: 1).cgColor
        let label = NSTextField(labelWithString: text)
        label.font = .systemFont(ofSize: 15, weight: .medium)
        label.textColor = NSColor(calibratedWhite: 0.72, alpha: 1)
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([label.topAnchor.constraint(equalTo: view.topAnchor, constant: 14),
                                     label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 15)])
        return view
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        let button = NSButton(title: title, target: self, action: action)
        button.bezelStyle = .rounded
        button.controlSize = .regular
        return button
    }

    @objc private func start() { launch("standard") }
    @objc private func aniscrOnly() { launch("Aniscr") }
    @objc private func iinaOnly() { launch("IINA") }
    @objc private func live() { launch("live") }

    @objc private func stop() {
        guard let worker, worker.isRunning else { return }
        status.stringValue = "Stopping and saving evidence…"
        stopButton.isEnabled = false
        worker.terminate()
    }

    @objc private func viewReport() {
        if let latestReport { reportWindow.show(latestReport) }
    }

    @objc private func toggleOSD() {
        if osdButton.state == .on {
            for row in latestRows.values { displayOSD(row) }
        } else {
            hideOverlays()
        }
    }

    private func updateButtons() {
        let idle = worker == nil
        startButton.isEnabled = idle
        stopButton.isEnabled = !idle
        previewButtons.forEach { $0.isEnabled = idle }
        reportButton.isEnabled = latestReport != nil
    }

    private func launch(_ mode: String) {
        guard worker == nil, let resources = Bundle.main.resourceURL else { return }
        latestRows.removeAll()
        runURL = nil
        activeMode = mode
        finishedMessage = false
        reachedEOF = false
        processExited = false
        input.removeAll()
        progress.doubleValue = 0
        status.stringValue = "Checking the macOS session…"
        osdButton.state = mode == "standard" ? .off : .on
        let process = Process()
        let pipe = Pipe()
        let errors = Pipe()
        process.standardOutput = pipe
        process.standardError = errors
        process.standardInput = FileHandle.nullDevice
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        let git = (try? String(contentsOf: resources.appendingPathComponent("revision.txt"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        process.arguments = [
            resources.appendingPathComponent("Worker/benchmark.py").path, mode,
            "--native", resources.appendingPathComponent("libBenchNative.dylib").path,
            "--config", resources.appendingPathComponent("Config").path,
            "--project", workspace.path, "--media-root", URL(fileURLWithPath: NSHomeDirectory())
                .appendingPathComponent("Movies", isDirectory: true).path,
            "--output", output.path, "--app-pid", String(ProcessInfo.processInfo.processIdentifier),
            "--commit", git, "--live-status"
        ]
        if mode == "standard",
           let index = CommandLine.arguments.firstIndex(of: "--retry-run"),
           CommandLine.arguments.indices.contains(index + 1) {
            process.arguments?.append(contentsOf: ["--retry-from", CommandLine.arguments[index + 1]])
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PYTHONPATH"] = resources.appendingPathComponent("FrozenBench").path
        environment["PYTHONDONTWRITEBYTECODE"] = "1"
        environment["PYTHONNOUSERSITE"] = "1"
        process.environment = environment
        pipe.fileHandleForReading.readabilityHandler = { [weak self] file in
            let data = file.availableData
            if data.isEmpty {
                file.readabilityHandler = nil
                DispatchQueue.main.async { self?.consume(data, eof: true) }
            } else {
                DispatchQueue.main.async { self?.consume(data) }
            }
        }
        errors.fileHandleForReading.readabilityHandler = { file in
            let data = file.availableData
            if data.isEmpty {
                file.readabilityHandler = nil
            } else {
                FileHandle.standardError.write(data)
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.processEnded(process) }
        }
        do {
            try process.run()
            worker = process
            updateButtons()
            if let screen = window.screen ?? NSScreen.main {
                window.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - window.frame.width / 2,
                                              y: screen.visibleFrame.minY + 36))
            }
        } catch {
            worker = nil
            activeMode = nil
            updateButtons()
            status.stringValue = "Could not launch the benchmark worker. \(error.localizedDescription)"
        }
    }

    private var reachedEOF = false
    private var processExited = false

    private func processEnded(_ process: Process) {
        guard worker === process else { return }
        processExited = true
        finalizeWhenReady()
    }

    private func finalizeWhenReady() {
        guard reachedEOF, processExited else { return }
        reachedEOF = false
        processExited = false
        worker = nil
        activeMode = nil
        hideOverlays()
        updateButtons()
        if !finishedMessage {
            status.stringValue = "Worker exited before completion. \(runURL?.lastPathComponent ?? "No run directory")"
        }
        if quitting { NSApp.reply(toApplicationShouldTerminate: true) }
    }

    private func consume(_ data: Data, eof: Bool = false) {
        input.append(data)
        while let newline = input.firstIndex(of: 10) {
            let record = Data(input[..<newline])
            input.removeSubrange(...newline)
            if let value = (try? JSONSerialization.jsonObject(with: record)) as? [String: Any] { receive(value) }
        }
        if eof {
            reachedEOF = true
            finalizeWhenReady()
        }
    }

    private func receive(_ event: [String: Any]) {
        switch event["kind"] as? String {
        case "started":
            if let path = event["path"] as? String { runURL = URL(fileURLWithPath: path, isDirectory: true) }
        case "prepare_window":
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        case "stage":
            if let text = event["text"] as? String { status.stringValue = text }
        case "round":
            let player = event["player"] as? String ?? ""
            let mode = event["mode"] as? String == "no" ? "Software" : "VideoToolbox"
            let media = event["media"] as? String ?? ""
            let repeatNumber = event["repetition"] as? Int ?? 0
            let index = event["index"] as? Int ?? 0
            let valid = event["valid"] as? Int ?? 0
            let failed = event["failed"] as? Int ?? 0
            hideOverlays()
            latestRows.removeAll()
            status.stringValue = "\(player) · \(media) · \(mode) · repeat \(repeatNumber)/3     \(index)/72     \(valid) valid · \(failed) flagged · \(73 - index) remaining"
        case "round_finished":
            progress.doubleValue = event["index"] as? Double ?? 0
        case "sample":
            if let row = event["row"] as? [String: Any], let player = row["player"] as? String {
                latestRows[player] = row
                if activeMode != "standard" {
                    status.stringValue = activeMode == "live" ? "Live Compare · M01" : "\(player) · M01"
                }
                if osdButton.state == .on { displayOSD(row) }
            }
        case "finished":
            finishedMessage = true
            let outcome = event["status"] as? String ?? "Finished"
            let detail = event["reason"] as? String
            status.stringValue = detail.map { "\(outcome) · \($0)" } ?? outcome
            hideOverlays()
            if (event["report"] as? Bool) == true, let runURL {
                latestReport = runURL
                if !quitting {
                    reportWindow.show(runURL)
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
        default:
            break
        }
    }

    private func showLatestReportOnDisk() {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: output, includingPropertiesForKeys: nil)) ?? []
        latestReport = dirs.sorted { $0.lastPathComponent > $1.lastPathComponent }.first {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("COMPARISON.md").path)
        }
        updateButtons()
    }

    private func displayOSD(_ row: [String: Any]) {
        guard let player = row["player"] as? String else { return }
        let overlay = overlays[player] ?? OSDPanel()
        overlays[player] = overlay
        overlay.update(row)
    }

    private func hideOverlays() {
        overlays.values.forEach { $0.orderOut(nil) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if worker == nil { return .terminateNow }
        quitting = true
        stop()
        return .terminateLater
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window.makeKeyAndOrderFront(nil)
        return true
    }
}
