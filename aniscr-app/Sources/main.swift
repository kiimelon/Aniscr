import AppKit

@MainActor
final class AniscrApplication: NSObject, NSApplicationDelegate {
    private let player = PlayerController()
    private var pendingOpen: [URL] = []
    private var started = false
    private var quitting = false
    private var finishedShutdown = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            let options = try LaunchOptions(arguments: Array(CommandLine.arguments.dropFirst()))
            #if ANISCR_GPU_OPTIMIZED_ENGINE
            // Keep GPU timing available to benchmark clients.
            // Explicit process environment values take precedence.
            let diagnostic = options.socket != nil
            guard setenv("ANISCR_DISABLE_VK_TIMERS",
                         diagnostic ? "0" : "1", 0) == 0,
                  setenv("MVK_CONFIG_SYNCHRONOUS_QUEUE_SUBMITS",
                         diagnostic ? "1" : "0", 0) == 0,
                  setenv("MVK_CONFIG_USE_METAL_ARGUMENT_BUFFERS", "0", 0) == 0 else {
                throw LaunchError("Could not configure GPU runtime mode.")
            }
            #endif
            let files = pendingOpen.isEmpty ? options.file.map { [$0] } ?? [] : pendingOpen
            player.start(socket: options.socket, file: files.count == 1 ? files.first : nil)
            if files.count > 1 { player.openFiles(files) }
            pendingOpen = []
            started = true
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .critical
            alert.messageText = "Aniscr Could Not Start"
            alert.informativeText = error.localizedDescription
            alert.runModal()
            NSApp.terminate(nil)
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty else { return }
        if started {
            player.openFiles(files)
        } else {
            pendingOpen.append(contentsOf: files)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        player.reopen()
        return false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard started, !finishedShutdown else { return .terminateNow }
        guard !quitting else { return .terminateCancel }
        quitting = true
        // Keep the regular AppKit event loop running while macvk releases
        // its window on the main queue. AppKit's terminate-later modal loop
        // can stall a main-queue teardown when quit originated from IPC.
        player.shutdown { [weak self] in
            self?.finishedShutdown = true
            NSApp.terminate(nil)
        }
        return .terminateCancel
    }
}

struct LaunchOptions {
    let socket: String?
    let file: URL?

    init(arguments: [String]) throws {
        var arguments = arguments.makeIterator()
        var socket: String?
        var file: URL?
        var literal = false
        while let argument = arguments.next() {
            if !literal, argument == "--" {
                literal = true
            } else if !literal, argument == "--benchmark-socket" {
                guard socket == nil, let value = arguments.next() else {
                    throw LaunchError("Pass one absolute path after --benchmark-socket.")
                }
                try Self.validateSocket(value)
                socket = value
            } else if !literal, argument.hasPrefix("-psn_") {
                continue
            } else {
                guard file == nil, literal || !argument.hasPrefix("-") else {
                    throw LaunchError("Usage: Aniscr [--benchmark-socket /absolute/private/directory/socket] [--] [file]")
                }
                file = URL(fileURLWithPath: argument).standardizedFileURL
            }
        }
        self.socket = socket
        self.file = file
    }

    private static func validateSocket(_ path: String) throws {
        let address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        let url = URL(fileURLWithPath: path)
        let parent = url.deletingLastPathComponent().path
        var directory = stat()
        guard path.hasPrefix("/"), path == url.standardizedFileURL.path,
              path.utf8.count < capacity - 1,
              lstat(parent, &directory) == 0,
              directory.st_mode & S_IFMT == S_IFDIR,
              directory.st_mode & 0o077 == 0,
              directory.st_uid == getuid(),
              lstat(path, &directory) == -1, errno == ENOENT else {
            throw LaunchError("The benchmark socket needs an unused absolute path in a directory owned by you with mode 0700.")
        }
    }
}

struct LaunchError: LocalizedError {
    let errorDescription: String?

    init(_ message: String) {
        errorDescription = message
    }
}

// Keep mpv's standalone icon logic from replacing the bundle's icon.
setenv("MPVBUNDLE", "true", 1)
let application = NSApplication.shared
let delegate = AniscrApplication()
application.delegate = delegate
application.setActivationPolicy(.regular)
application.run()
withExtendedLifetime(delegate) {}
