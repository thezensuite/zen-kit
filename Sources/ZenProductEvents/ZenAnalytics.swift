import Foundation

/// An independent producer per tool. A plug-in uses the host's signed configuration.
public final class ZenAnalytics: Sendable {
    public enum Product: String, CaseIterable, Codable, Sendable {
        case ZenSuite, SwitchZen, BarZen, ClipboardZen, LayoutZen, ShelfZen

        public var action: String? {
            switch self {
            case .ZenSuite: return nil
            case .SwitchZen: return "window_switched"
            case .BarZen: return "visibility_changed"
            case .ClipboardZen: return "item_selected"
            case .LayoutZen: return "window_placed"
            case .ShelfZen: return "item_collected"
            }
        }

        public func distribution(in bundle: String?) -> String? {
            if self == .ZenSuite { return bundle == "com.thezensuite.ZenSuite" ? "suite" : nil }
            if bundle == "com.thezensuite.ZenSuite" { return "plugin" }
            return bundle == "com.thezensuite." + rawValue ? "standalone" : nil
        }
    }

    public enum Management: String, Sendable {
        case selected = "tool_selected", enabled = "tool_enabled"
        case disabled = "tool_disabled", failed = "tool_failed"
    }

    struct Event: Codable, Sendable {
        let eventID: UUID
        let deviceID: UUID
        let sessionID: UUID
        let product: Product
        let distribution: String
        let event: String
        let tool: Product?
        let occurredAt: Int64
        let hostVersion: String
        let osMajor: Int
        enum CodingKeys: String, CodingKey {
            case eventID = "event_id", deviceID = "device_id", sessionID = "session_id"
            case product, distribution, event, tool
            case occurredAt = "occurred_at", hostVersion = "host_version", osMajor = "os_major"
        }
    }

    private static let sessionID = UUID()
    private let product: Product
    private let pipeline: ProductPipeline
    private let distribution: String
    private let version: String

    // The existing aggregate endpoint never opts in to linkable events.
    public static func configured(_ product: Product) -> ZenAnalytics? {
        #if DEBUG
        return nil
        #else
        let bundle = Bundle.main
        guard let host = bundle.bundleIdentifier, !CommandLine.arguments.contains("--demo"),
              !CommandLine.arguments.contains("--smoke"), let distribution = product.distribution(in: host),
              let info = bundle.infoDictionary,
              info["ZenProductEventsEnabled"] as? Bool == true,
              let group = info["ZenAnalyticsGroup"] as? String,
              group.range(of: #"^[A-Z0-9]{10}\.com\.thezensuite\.analytics$"#, options: .regularExpression) != nil,
              let url = (info["ZenProductEventsURL"] as? String).flatMap(URL.init(string:)),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, url.lastPathComponent == "product-events",
              let version = info["CFBundleShortVersionString"] as? String,
              version.range(of: #"^[0-9]{1,6}(\.[0-9]{1,6}){2}$"#, options: .regularExpression) != nil,
              let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let transport = EventTransport()
        let directory = root.appendingPathComponent(host).appendingPathComponent("ProductEvents")
        let name = product.rawValue + "-" + distribution + ".json"
        return ZenAnalytics(product, distribution: distribution, version: version,
            identity: SharedIdentity(accessGroup: group), file: directory.appendingPathComponent(name),
            send: { await transport.post($0, to: url) })
        #endif
    }

    init(_ product: Product, distribution: String, version: String, identity: SharedIdentity,
         file: URL, send: @escaping ProductPipeline.Send) {
        self.product = product
        self.distribution = distribution
        self.version = version
        pipeline = ProductPipeline(identity: identity, file: file, send: send)
        Task { await pipeline.flush() }
    }

    public func completed() {
        guard let action = product.action else { return }
        record(action)
    }

    public func launched() {
        if distribution != "plugin" { record("app_launched") }
    }

    public func manage(_ action: Management, tool: Product) {
        guard product == .ZenSuite, tool != .ZenSuite else { return }
        record(action.rawValue, tool)
    }

    public func updateFailed() {
        if product == .ZenSuite { record("update_failed") }
    }

    private func record(_ name: String, _ tool: Product? = nil) {
        let time = Int64(Date().timeIntervalSince1970 * 1000)
        let id = UUID()
        Task {
            await pipeline.enqueue { device in
                Event(eventID: id, deviceID: device, sessionID: Self.sessionID,
                      product: product, distribution: distribution, event: name, tool: tool,
                      occurredAt: time, hostVersion: version,
                      osMajor: ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
            }
        }
    }
}

actor ProductPipeline {
    typealias Event = ZenAnalytics.Event
    typealias Send = @Sendable (Event) async -> Int
    private let identity: SharedIdentity
    private let file: URL
    private let send: Send
    private var pending: [Event] = []
    private var sending = false
    private var retry: Task<Void, Never>?
    private var delay = 15

    init(identity: SharedIdentity, file: URL, send: @escaping Send) {
        self.identity = identity
        self.file = file
        self.send = send
    }

    private var loaded = false
    private func load() {
        guard !loaded else { return }
        loaded = true
        if let data = try? Data(contentsOf: file),
           let stored = try? JSONDecoder().decode([Event].self, from: data) {
            pending = Array(stored.suffix(512))
        }
    }

    private func save() {
        if pending.isEmpty { try? FileManager.default.removeItem(at: file); return }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try JSONEncoder().encode(pending).write(to: file, options: .atomic)
        } catch { /* Keep the bounded in-memory queue. */ }
    }

    func enqueue(_ make: @Sendable (UUID) -> Event) async {
        guard let device = identity.resolve() else { return }
        load()
        pending.append(make(device))
        if pending.count > 512 { pending.removeFirst() }
        save()
        if retry == nil { await flush() }
    }

    func flush() async {
        guard !sending else { return }
        load()
        guard !pending.isEmpty, let device = identity.resolve() else { return }
        sending = true
        defer { sending = false }
        while let item = pending.first {
            let age = Int64(Date().timeIntervalSince1970 * 1000) - item.occurredAt
            if item.deviceID == device && (0..<172800000).contains(age) {
                let status = await send(item)
                if status == 408 || status == 429 || status >= 500 {
                    if retry == nil {
                        let seconds = delay
                        delay = min(delay * 2, 1800)
                        retry = Task { [weak self] in
                            try? await Task.sleep(for: .seconds(seconds))
                            await self?.resume()
                        }
                    }
                    return
                }
                delay = 15
            }
            pending.removeAll { $0.eventID == item.eventID }
            save()
        }
    }

    private func resume() async {
        retry = nil
        await flush()
    }
}

private final class EventTransport: NSObject, URLSessionTaskDelegate, Sendable {
    private let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config)
    }()

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func post(_ item: ZenAnalytics.Event, to url: URL) async -> Int {
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        do {
            request.httpBody = try JSONEncoder().encode(item)
            let (_, response) = try await session.data(for: request, delegate: self)
            return (response as? HTTPURLResponse)?.statusCode ?? 503
        } catch { return 503 }
    }
}
