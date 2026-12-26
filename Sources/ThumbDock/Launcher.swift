import AppKit

@main struct Launcher {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let smoke = CommandLine.arguments.contains("--self-test")
        let recorder = EventRecorder()
        let controller = App(testTransport: smoke ? { recorder.events.append($0) } : nil)
        application.delegate = controller
        if smoke {
            Task { @MainActor in
                do {
                    try await Task.sleep(nanoseconds: 175_000_000)
                    try await controller.runChecks(recorder)
                    #if DEBUG
                    if let path = ProcessInfo.processInfo.environment["THUMBDOCK_PREVIEWS"] {
                        try await controller.previews(at: URL(fileURLWithPath: path))
                    }
                    #endif
                    application.terminate(nil)
                } catch {
                    print("FAIL", error)
                    exit(1)
                }
            }
        }
        withExtendedLifetime(controller) { application.run() }
    }
}
