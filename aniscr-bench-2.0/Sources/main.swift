import AppKit

let application = NSApplication.shared
let controller = BenchmarkController()
application.delegate = controller
application.setActivationPolicy(.regular)
application.run()
