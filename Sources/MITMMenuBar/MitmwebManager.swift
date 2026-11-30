import AppKit
import CryptoKit
import SystemConfiguration

@MainActor
final class MitmwebManager: ObservableObject {
    enum State { case idle, starting, running, stopping }
    @Published private(set) var state = State.idle
    @Published var message: String?
    @Published private(set) var webPort: Int
    private var process: Process?
    private var readiness: Task<Void, Never>?
    private var scope: CaptureScope?

    init() {
        let saved = UserDefaults.standard.integer(forKey: "webPort")
        webPort = (1...65535).contains(saved) && saved != 8080 ? saved : 8081
    }

    func savePort(_ port: Int) {
        guard state == .idle, (1...65535).contains(port), port != 8080 else { return }
        webPort = port
        UserDefaults.standard.set(port, forKey: "webPort")
    }

    nonisolated static func arguments(for scope: CaptureScope, webPort: Int, addon: String) -> [String] {
        ["--mode", "regular", "--listen-host", "127.0.0.1", "--listen-port", "8080",
         "--web-host", "127.0.0.1", "--web-port", String(webPort),
         "--allow-hosts", scope.pattern, "--set", "connection_strategy=lazy", "-s", addon]
    }

    func start(_ selected: CaptureScope) {
        guard state == .idle else { return }
        message = nil
        // An older build may have left a manual system proxy enabled.
        let settings = SCDynamicStoreCopyProxies(nil) as? [String: Any] ?? [:]
        for scheme in ["HTTP", "HTTPS"] where settings[scheme + "Enable"] as? Int == 1 {
            if ["127.0.0.1", "localhost"].contains(settings[scheme + "Proxy"] as? String ?? ""),
               settings[scheme + "Port"] as? Int == 8080 {
                message = "Turn off the old localhost proxy in Network settings before starting capture."
                return
            }
        }
        let paths = ["/opt/homebrew/bin/mitmweb", "/usr/local/bin/mitmweb", "/usr/bin/mitmweb"]
            + (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map { "\($0)/mitmweb" }
        guard let path = paths.first(where: FileManager.default.isExecutableFile(atPath:)) else {
            message = "Install mitmproxy to start capture: brew install mitmproxy."
            return
        }
        let child = Process()
        let token = UUID().uuidString
        child.executableURL = URL(fileURLWithPath: path)
        child.arguments = Self.arguments(for: selected, webPort: webPort, addon: OverridePaths.script.path)
        var env = ProcessInfo.processInfo.environment
        env["MITMMENUBAR_PAC"] = selected.pac
        env["MITMMENUBAR_HOSTS"] = selected.hosts.joined(separator: ",")
        env["MITMMENUBAR_READY_TOKEN"] = token
        env["MITMMENUBAR_PARENT_PID"] = String(ProcessInfo.processInfo.processIdentifier)
        child.environment = env
        child.standardError = FileHandle.nullDevice
        child.standardOutput = FileHandle.nullDevice
        child.terminationHandler = { [weak self] ended in
            Task { @MainActor in
                guard let self, self.process === ended else { return }
                if self.state != .stopping {
                    self.message = "Capture exited. Check that ports 8080 and \(self.webPort) are available."
                }
                self.readiness?.cancel()
                self.process = nil
                self.scope = nil
                self.state = .idle
            }
        }
        do { try child.run() } catch { message = error.localizedDescription; return }
        process = child
        scope = selected
        state = .starting
        UserDefaults.standard.set(selected.hosts.joined(separator: ", "), forKey: "captureHosts")
        // Probe this launch's addon, not merely a socket someone else could own.
        readiness = Task {
            let config = URLSessionConfiguration.ephemeral
            config.connectionProxyDictionary = [:]
            config.timeoutIntervalForRequest = 0.5
            let session = URLSession(configuration: config)
            defer { session.invalidateAndCancel() }
            let url = URL(string: CaptureScope.pacURL)!
            for _ in 0..<40 {
                guard !Task.isCancelled, process === child, state == .starting else { return }
                if let (data, response) = try? await session.data(from: url),
                   (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "X-Capture-Session") == token,
                   data == Data(selected.pac.utf8), process === child, state == .starting, child.isRunning {
                    state = .running
                    return
                }
                try? await Task.sleep(nanoseconds: 200_000_000)
            }
            guard state == .starting, process === child else { return }
            message = "Capture failed its startup check. Check the proxy and console ports."
            stop()
        }
    }

    func stop() {
        guard let process, state != .stopping else { return }
        state = .stopping
        readiness?.cancel()
        if process.isRunning { process.terminate() }
    }

    func openDebugBrowser() {
        guard state == .running, let scope else { return }
        guard let chrome = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") else {
            message = "Install Google Chrome or use Copy setup URL in a client that supports automatic proxy configuration."
            return
        }
        // A profile cannot adopt new proxy arguments while another Chrome process
        // owns it. Give each host selection its own persistent debug profile.
        let digest = SHA256.hash(data: Data(scope.pac.utf8)).prefix(12).map { String(format: "%02x", $0) }.joined()
        let profile = OverridePaths.dir.appendingPathComponent("browsers/\(digest)")
        // Embed the routing policy so this browser can always route unrelated
        // traffic directly, including when the capture listener is stopped.
        let pac = "data:application/x-ns-proxy-autoconfig;base64," + Data(scope.pac.utf8).base64EncodedString()
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = ["--user-data-dir=\(profile.path)", "--proxy-pac-url=\(pac)",
                            "--no-first-run", "--no-default-browser-check", "--new-window", "about:blank"]
        NSWorkspace.shared.openApplication(at: chrome, configuration: config) { _, error in
            if let error { Task { @MainActor in self.message = error.localizedDescription } }
        }
    }
}
