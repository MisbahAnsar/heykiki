import AppKit
import Security
import NudgeCore

/// Pro licence: activate a key from the website purchase, remember it, re-check it with the
/// server about once a day, and keep Pro working offline for a week. Talks only to HeyKiki's server, which
/// forwards to Dodo Payments. The licence is stored in a private file (see Storage below).
@MainActor
final class LicenseManager: ObservableObject {
    @Published private(set) var record: LicenseRecord?
    @Published private(set) var busy = false
    /// Last problem or note to show next to the key field.
    @Published private(set) var message: String?
    /// Called whenever Pro on/off may have changed.
    var onChange: (() -> Void)?

    private let base: URL
    private var wakeObserver: NSObjectProtocol?
    private static let service = AppIdentity.bundleID + ".license"
    private static let account = "pro"

    init(base: URL) {
        self.base = base
        record = Self.loadFile()
        migrateFromKeychainIfNeeded()
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.revalidate(force: false) }
        }
    }

    deinit { if let o = wakeObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) } }

    var isActive: Bool { LicensePolicy.isActive(record) }

    // MARK: Activate / deactivate

    func activate(_ raw: String) async {
        let key = LicensePolicy.normalize(raw)
        guard !key.isEmpty else { message = LicenseFailure.empty.description; return }
        guard LicensePolicy.looksLikeKey(key) else { message = LicenseFailure.notFound.description; return }
        busy = true; message = nil
        defer { busy = false }
        let name = ProcessInfo.processInfo.hostName
        switch await post("api/license/activate", LicenseAPI.activateBody(key: key, deviceName: name), parse: LicenseAPI.parseActivation) {
        case .success(let a):
            let new = LicenseAPI.record(key: key, activation: a)
            record = new
            Self.save(new)
            message = nil
            Log.app.info("License activated (\(new.tier.label, privacy: .public))")
            onChange?()
        case .failure(let f):
            message = f.description
        }
    }

    /// Frees this Mac's activation (so the key can move to another Mac) and removes the key from here.
    func deactivate() async {
        guard let r = record else { return }
        busy = true; message = nil
        defer { busy = false }
        let result: Result<Bool, LicenseFailure> = await post("api/license/deactivate", LicenseAPI.deactivateBody(key: r.key, instanceID: r.instanceID)) { status, _ in
            (200..<300).contains(status) || status == 404 || status == 403 ? .success(true) : .failure(.server(status))
        }
        switch result {
        case .success:
            record = nil; Self.save(nil)
            Log.app.info("Pro license deactivated on this Mac")
            onChange?()
        case .failure(let f):
            message = f.description + " The key is still active on this Mac."
        }
    }

    // MARK: Talking to HeyKiki's server

    /// Who is asking: the licence and this Mac's activation. A local development server gets nothing unless a
    /// developer turns it on (`NudgeDevSendLicense`), so a live key never lands on a test server by accident.
    func headers(for endpoint: URL) -> [String: String] {
        if let host = endpoint.host, host == "localhost" || host == "127.0.0.1",
           !(UserDefaults.standard.bool(forKey: SettingsKeys.developerMode) && UserDefaults.standard.bool(forKey: "NudgeDevSendLicense")) { return [:] }
        guard let r = record, isActive else { return [:] }
        var out = ["x-heykiki-license": r.key, "x-heykiki-instance": r.instanceID]
        if r.tier == .basic { out["x-heykiki-plan"] = "basic" }
        return out
    }

    /// Today's and this month's usage, for Settings. Nil when the server can't say.
    func usage() async -> UsageReport? {
        let url = base.appendingPathComponent("api/usage")
        let headers = headers(for: url)
        guard !headers.isEmpty else { return nil }
        var request = URLRequest(url: url, timeoutInterval: 10)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return UsageReport.parse(data)
    }

    // MARK: Re-check

    /// Checks with the server when the last check is a day old (or `force`). Network trouble keeps Pro on
    /// (offline grace); only a definite "invalid" answer removes it.
    func revalidate(force: Bool) async {
        guard let r = record else { return }
        guard force || LicensePolicy.needsRevalidation(r) else { return }
        switch await post("api/license/validate", LicenseAPI.validateBody(key: r.key, instanceID: r.instanceID), parse: LicenseAPI.parseValidation) {
        case .success(let v) where v.valid:
            record?.lastValidAt = Date()
            record?.rejectedAt = nil
            if let plan = v.plan, !plan.isEmpty {
                let tier = PlanCatalog.resolve(productID: v.productID, metadataPlan: plan, entitlement: plan,
                                               existing: record?.tier)
                record?.plan = tier.rawValue
            }
            Self.save(record)
            message = nil
            onChange?()
        case .success:
            suspend()
        case .failure(let f) where f.revokesAccess:
            suspend()
        case .failure(let f):
            Log.app.notice("License check skipped (\(String(describing: f), privacy: .public)); grace period still applies")
            onChange?()   // grace may have run out
        }
    }

    /// The server said the subscription isn't active. The key stays on this Mac (inactive) and is checked again, so a
    /// renewal brings Pro back without pasting the key; "Remove" in Settings still deletes it.
    private func suspend() {
        record?.rejectedAt = Date()
        Self.save(record)
        message = Self.rejectedMessage
        Log.app.notice("Pro license not active on the server; key kept for a later check")
        onChange?()
    }

    static let rejectedMessage = "Your subscription isn't active right now. Check it at customer.dodopayments.com or email us. If you just renewed, press Check again."

    var isRejected: Bool { record?.rejectedAt != nil }

    // MARK: Network

    private func post<T>(_ path: String, _ body: Data, parse: (Int, Data) -> Result<T, LicenseFailure>) async -> Result<T, LicenseFailure> {
        var req = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = body
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            return parse((resp as? HTTPURLResponse)?.statusCode ?? 0, data)
        } catch {
            return .failure(.network)
        }
    }

    // MARK: Storage
    //
    // The licence is kept in a private file (mode 600) in Application Support, not the Keychain: a Keychain read
    // blocks the main thread behind a macOS "allow access?" dialog whenever the app's code signature changes
    // (every update or rebuild), which froze the app at launch. A licence key is not a password, and Dodo can
    // revoke it. Earlier builds used the Keychain: that item is migrated once, in the background.

    private static var fileURL: URL? {
        NudgeConfig.defaultFileURL?.deletingLastPathComponent().appendingPathComponent("license.json")
    }

    private static func loadFile() -> LicenseRecord? {
        guard let url = fileURL, let d = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(LicenseRecord.self, from: d)
    }

    private static func save(_ r: LicenseRecord?) {
        guard let url = fileURL else { return }
        guard let r else { try? FileManager.default.removeItem(at: url); return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        guard let d = try? enc.encode(r) else { return }
        try? d.write(to: url, options: [.atomic])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// One-time move of a licence saved by an older build in the Keychain. Runs off the main thread, so a macOS
    /// permission dialog can never freeze the app; if you never answer it, nothing happens.
    private func migrateFromKeychainIfNeeded() {
        guard record == nil else { return }
        let service = Self.service, account = Self.account
        Task.detached(priority: .utility) { [weak self] in
            var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
            // Existence check first (no data, no prompt).
            q[kSecMatchLimit as String] = kSecMatchLimitOne
            guard SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess else { return }
            q[kSecReturnData as String] = true
            var out: CFTypeRef?
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return }
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            guard let r = try? dec.decode(LicenseRecord.self, from: d) else { return }
            await self?.adoptMigrated(r)
            SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account] as CFDictionary)
        }
    }

    /// Keeps a licence found by the Keychain migration, unless one was activated in the meantime.
    private func adoptMigrated(_ r: LicenseRecord) {
        guard record == nil else { return }
        record = r
        Self.save(r)
        onChange?()
    }
}
