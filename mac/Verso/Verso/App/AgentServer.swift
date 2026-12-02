// Verso for AI agents (ARCHITECTURE.md, "Verso for AI agents"): while Settings, AI, has it on, the app serves the Model
// Context Protocol on a Unix socket in its App Group container, which only this user's processes signed with the group
// reach; `Verso --mcp`, the app's own binary, is the stdio server an agent starts, passing each line between the agent
// and the socket (AgentBridge). The protocol and the tools' names are the shared core's (`verso_core::mcp`), the same
// as Linux's; the tools themselves are AgentTools.

import AppKit
import Darwin
import Observation
import OSLog
import VersoCore

/// AI's settings, and the server that serves while they say so.
@MainActor @Observable
final class AgentServer {
    static let shared = AgentServer()

    /// Settings, AI: Let AI Agents Use Verso. Off by default. `open -a Verso --args -ai.mcp YES` turns it on for one run.
    nonisolated static let enabledKey = "ai.mcp"
    /// Allow Pictures of Verso's Windows: on by default, once agents may use Verso at all.
    nonisolated static let picturesKey = "ai.pictures"
    /// Allow Changing Verso's Settings: off by default.
    nonisolated static let settingsKey = "ai.settings"

    /// How many agents are connected.
    private(set) var connections = 0
    /// Why the server could not start, if it could not.
    private(set) var failure: String?

    @ObservationIgnored private var listener: Int32 = -1
    @ObservationIgnored private var accepting: DispatchSourceRead?
    @ObservationIgnored private var clients: [ObjectIdentifier: AgentConnection] = [:]
    @ObservationIgnored private var watching: NSObjectProtocol?
    @ObservationIgnored let queue = DispatchQueue(label: "dev.hviid.Verso.agents")
    @ObservationIgnored private let log = Logger(subsystem: "dev.hviid.Verso", category: "ai")

    /// Where the app serves: in the App Group container, which the app's own binary reaches from a shell too.
    nonisolated static var socketPath: String {
        let group = Bundle.main.object(forInfoDictionaryKey: "VersoAppGroup") as? String ?? ""
        let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
            ?? FileManager.default.temporaryDirectory
        return container.appendingPathComponent("mcp.sock").path
    }

    nonisolated static var isOn: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    nonisolated static var allowsPictures: Bool { UserDefaults.standard.object(forKey: picturesKey) as? Bool ?? true }
    nonisolated static var allowsSettings: Bool { UserDefaults.standard.bool(forKey: settingsKey) }

    /// Verso's version and build, as the agent is told.
    nonisolated static var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "0.0.0"
        guard let build = info["CFBundleVersion"] as? String, build != version else { return version }
        return "\(version) (\(build))"
    }

    /// Serves while the setting says so, from now on: a change of it, from Settings or anywhere, starts or stops it.
    func watch() {
        update()
        watching = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { AgentServer.shared.update() }
        }
    }

    private func update() {
        if Self.isOn != (listener >= 0) { log.info("AI agents \(Self.isOn ? "on" : "off", privacy: .public)") }
        if Self.isOn, listener < 0 { start() } else if !Self.isOn, listener >= 0 { stop() }
    }

    private func start() {
        failure = nil
        let path = Self.socketPath
        unlink(path)
        guard var address = AgentSocket.address(path) else { failure = tr("The socket's path is too long.", comment: "In Settings, AI, when Verso cannot start its server for AI agents because the path of its socket file is too long."); return }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { failure = String(cString: strerror(errno)); return }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(socket, 4) == 0 else {
            failure = String(cString: strerror(errno))
            log.error("AI agents cannot be served at \(path, privacy: .public): \(self.failure ?? "", privacy: .public)")
            Darwin.close(socket)
            return
        }
        log.info("AI agents served at \(path, privacy: .public)")
        _ = fcntl(socket, F_SETFL, fcntl(socket, F_GETFL) | O_NONBLOCK)
        listener = socket
        accepting = Self.accepting(on: socket, queue: queue, log: log)
    }

    /// The listener's source: each agent accepted on the agents' queue, then connected on the main actor. Not the main
    /// actor's own code, which its queue would run.
    private nonisolated static func accepting(on socket: Int32, queue: DispatchQueue, log: Logger) -> DispatchSourceRead {
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler { @Sendable in
            let client = accept(socket, nil, nil)
            guard client >= 0 else { log.error("An AI agent could not be accepted: \(String(cString: strerror(errno)), privacy: .public)"); return }
            // This user's own processes alone.
            var user: uid_t = 0
            var group: gid_t = 0
            guard getpeereid(client, &user, &group) == 0, user == getuid() else {
                log.error("An AI agent of another user was refused")
                Darwin.close(client)
                return
            }
            // Blocking, unlike the listener it came from: its reads come when it is readable, and a long write (a
            // picture) waits for the other end rather than failing.
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            // An agent gone in the middle of an answer fails the write; it never signals the app.
            var on: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
            Task { @MainActor in AgentServer.shared.connect(client) }
        }
        source.setCancelHandler { @Sendable in Darwin.close(socket) }
        source.resume()
        return source
    }

    private func stop() {
        accepting?.cancel()
        accepting = nil
        listener = -1
        unlink(Self.socketPath)
        for client in clients.values { client.abandon() }
        clients = [:]
        connections = 0
    }

    private func connect(_ descriptor: Int32) {
        guard listener >= 0 else { Darwin.close(descriptor); return }
        let connection = AgentConnection(descriptor: descriptor, queue: queue)
        let key = ObjectIdentifier(connection)
        clients[key] = connection
        connections = clients.count
        log.info("An AI agent connected")
        connection.start(line: { line in AgentServer.answer(line, on: connection) },
                         ended: { Task { @MainActor in
                             AgentServer.shared.log.info("An AI agent left")
                             AgentServer.shared.clients[key] = nil
                             AgentServer.shared.connections = AgentServer.shared.clients.count
                         } })
    }

    /// A line from an agent: answered by the core, or a tool run on the main actor and its result written back.
    private nonisolated static func answer(_ line: String, on connection: AgentConnection) {
        let handled = mcpHandle(line: line, pictures: allowsPictures, settings: allowsSettings, version: version)
        if let reply = handled.reply { connection.write(reply) }
        guard let id = handled.id, let tool = handled.tool else { return }
        let arguments = handled.arguments ?? "{}"
        connection.call { await AgentTools.run(tool, arguments: arguments, id: id) }
    }
}

/// An agent's connection: lines read as they come on the agents' queue; its tools run one after another on the main
/// actor, in the order they came; and lines written whole on a queue of its own, so an agent that stops reading holds
/// up neither the window nor another agent. The agent closing its end stops the reading, and the connection closes once
/// every call it made has been answered; the server stopping closes it without waiting.
final class AgentConnection: @unchecked Sendable {
    /// A line longer than this ends the connection: no request of the protocol's comes near it.
    static let longestLine = 1 << 20

    private let descriptor: Int32
    private let queue: DispatchQueue
    private let writes = DispatchQueue(label: "dev.hviid.Verso.agent")
    private let lock = NSLock()
    private var reading: DispatchSourceRead?
    private var pending = Data()
    /// Set once reading has stopped (the agent's end closed, or the server stopping): the descriptor closes once no
    /// call is left.
    private var readingDone = false
    private var abandoned = false
    private var closed = false
    private var calls = 0
    private var lastCall: Task<Void, Never>?
    private var ended: (@Sendable () -> Void)?

    init(descriptor: Int32, queue: DispatchQueue) {
        self.descriptor = descriptor
        self.queue = queue
        // A write the agent does not take within half a minute fails, and the connection with it.
        var timeout = timeval(tv_sec: 30, tv_usec: 0)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    }

    func start(line: @escaping @Sendable (String) -> Void, ended: @escaping @Sendable () -> Void) {
        self.ended = ended
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [self] in
            var buffer = [UInt8](repeating: 0, count: 65_536)
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EAGAIN || errno == EINTR { return }
            guard count > 0 else { source.cancel(); return }
            pending.append(contentsOf: buffer[0..<count])
            while let end = pending.firstIndex(of: UInt8(ascii: "\n")) {
                let text = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                pending.removeSubrange(pending.startIndex...end)
                if !text.trimmingCharacters(in: .whitespaces).isEmpty { line(text) }
            }
            if pending.count > Self.longestLine { abandon() }
        }
        // The descriptor closes only after the source is cancelled, and once no call waits to be answered.
        source.setCancelHandler { [self] in
            lock.lock()
            readingDone = true
            let finished = calls == 0 || abandoned
            lock.unlock()
            if finished { closeAfterWrites() }
        }
        reading = source
        source.resume()
    }

    /// A tool's call: run after the calls before it, its result written back.
    func call(_ run: @escaping @MainActor @Sendable () async -> String) {
        lock.lock()
        calls += 1
        let before = lastCall
        let call = Task { @MainActor in
            await before?.value
            let result = await run()
            self.write(result)
            self.answered()
        }
        lastCall = call
        lock.unlock()
    }

    private func answered() {
        lock.lock()
        calls -= 1
        let finished = readingDone && calls == 0
        lock.unlock()
        if finished { closeAfterWrites() }
    }

    func write(_ line: String) {
        writes.async { [self] in
            lock.lock()
            let gone = closed
            lock.unlock()
            guard !gone else { return }
            if !AgentSocket.writeAll(descriptor, Data((line + "\n").utf8)) { abandon() }
        }
    }

    /// Closes it without waiting for the calls in flight: the server stopping, a line too long, an agent gone.
    func abandon() {
        lock.lock()
        abandoned = true
        lock.unlock()
        queue.async { [self] in reading?.cancel() }
    }

    /// The descriptor closed after what was written before, once.
    private func closeAfterWrites() {
        writes.async { [self] in
            lock.lock()
            let already = closed
            closed = true
            lock.unlock()
            guard !already else { return }
            Darwin.close(descriptor)
            ended?()
        }
    }
}

/// The socket's plumbing, for the server and the bridge.
enum AgentSocket {
    static func address(_ path: String) -> sockaddr_un? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8) + [0]
        guard bytes.count <= MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return address
    }

    /// A connection to the socket at `path`; nil where nothing serves there.
    static func connect(_ path: String) -> Int32? {
        guard var address = address(path) else { return nil }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(socket, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { Darwin.close(socket); return nil }
        return socket
    }

    /// Writes all of `data`; false once the other end is gone.
    @discardableResult
    static func writeAll(_ descriptor: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let written = Darwin.write(descriptor, raw.baseAddress! + offset, raw.count - offset)
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { return false }
                offset += written
            }
            return true
        }
    }
}

/// `Verso --mcp`: the stdio server an agent starts. It passes the agent's lines to the app's socket and the app's to
/// the agent, starting Verso first where it is not running; without AI's switch on it says how to turn it on.
enum AgentBridge {
    static func run() -> Never {
        signal(SIGPIPE, SIG_IGN)
        let path = AgentServer.socketPath
        var socket = AgentSocket.connect(path)
        if socket == nil {
            guard AgentServer.isOn else {
                fail("Verso's AI agents are off. Turn on Let AI Agents Use Verso in Verso's Settings, AI.")
            }
            // Verso serves once it runs: start it, and wait for it.
            let bundle = Bundle.main.bundleURL
            DispatchQueue.global().async {
                NSWorkspace.shared.openApplication(at: bundle, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
            }
            let deadline = Date().addingTimeInterval(20)
            while socket == nil, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.25)
                socket = AgentSocket.connect(path)
            }
        }
        guard let socket else { fail("Verso did not start serving AI agents. Is it signed in, and is Let AI Agents Use Verso on?") }
        // The app's lines to the agent, until the app closes the connection.
        Thread.detachNewThread {
            var buffer = [UInt8](repeating: 0, count: 65_536)
            while true {
                let count = read(socket, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                guard count > 0, AgentSocket.writeAll(STDOUT_FILENO, Data(buffer[0..<count])) else { exit(0) }
            }
        }
        // The agent's lines to the app, until the agent closes its end; then the app's last answers, until it closes.
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(STDIN_FILENO, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0, AgentSocket.writeAll(socket, Data(buffer[0..<count])) else { break }
        }
        // The app answers the calls in flight, then closes, which ends the thread above.
        shutdown(socket, SHUT_WR)
        Thread.sleep(forTimeInterval: 60)
        exit(0)
    }

    private static func fail(_ reason: String) -> Never {
        FileHandle.standardError.write(Data((reason + "\n").utf8))
        exit(1)
    }
}
