import Foundation
import CryptoKit

// MARK: - Licence keys (Dodo Payments)
//
// The website takes the payment; the app only needs a licence key. The app talks to HeyKiki's own server
// (/api/license/*), which forwards to Dodo's public licence endpoints. Everything here is pure and tested.

/// What the app remembers about an activated licence (kept in the Keychain).
public struct LicenseRecord: Codable, Equatable, Sendable {
    public var key: String
    /// Dodo's activation id ("lki_…"): proves this Mac is one of the key's activations.
    public var instanceID: String
    public var activatedAt: Date
    /// Last time Dodo (via our server) said the key was valid.
    public var lastValidAt: Date
    public var email: String?
    /// `basic` or `pro`. Missing on licenses activated before plans existed: those stay Pro.
    public var plan: String?
    /// The server said the subscription isn't active (cancelled, on hold, refunded). The key is kept, so the next check
    /// after a renewal turns Pro back on without pasting it again.
    public var rejectedAt: Date?

    public init(key: String, instanceID: String, activatedAt: Date, lastValidAt: Date, email: String? = nil, plan: String? = nil) {
        self.key = key; self.instanceID = instanceID; self.activatedAt = activatedAt; self.lastValidAt = lastValidAt
        self.email = email; self.plan = plan
    }

    public var tier: PlanTier {
        switch (plan ?? "").lowercased() {
        case "basic": return .basic
        case "pro": return .pro
        default: return .pro
        }
    }

    /// A short fingerprint of the key (so local records never store the key itself).
    public var keyID: String { TrialLedger.keyID(for: key) }

    /// "••••3F9A" for display; the full key is never shown again.
    public var masked: String { "••••" + key.suffix(4).uppercased() }
}

public enum LicensePolicy {
    /// Check with the server at least this often while online.
    public static let revalidateAfter: TimeInterval = 24 * 3600
    /// Keep Pro working this long without being able to reach the server (planes, bad Wi-Fi).
    public static let offlineGrace: TimeInterval = 7 * 24 * 3600

    /// A rejected key is asked about again this often, so a renewal turns Pro back on soon.
    public static let recheckRejectedAfter: TimeInterval = 3600

    public static func needsRevalidation(_ r: LicenseRecord, now: Date = Date()) -> Bool {
        if let rejected = r.rejectedAt { return now.timeIntervalSince(rejected) >= recheckRejectedAfter }
        return now.timeIntervalSince(r.lastValidAt) >= revalidateAfter
    }

    /// True while the last successful check is recent enough and the server hasn't since said no.
    public static func isActive(_ r: LicenseRecord?, now: Date = Date()) -> Bool {
        guard let r, r.rejectedAt == nil else { return false }
        return now.timeIntervalSince(r.lastValidAt) < offlineGrace
    }

    /// Light clean-up for pasted keys: trims spaces, newlines and surrounding quotes. Case is kept (keys are case-sensitive).
    public static func normalize(_ raw: String) -> String {
        raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`")))
    }

    /// Cheap sanity check before hitting the network. Dodo decides what is really valid.
    public static func looksLikeKey(_ key: String) -> Bool {
        key.count >= 8 && key.count <= 128 && !key.contains(where: { $0.isWhitespace })
    }
}

public enum LicenseFailure: Error, Equatable, Sendable, CustomStringConvertible {
    case empty
    case notFound
    case inactive
    case limitReached
    case network
    case server(Int)

    public var description: String {
        switch self {
        case .empty: return "Paste your license key first."
        case .notFound: return "That license key wasn't found. Check it and try again."
        case .inactive: return "That license key isn't active (it may have been cancelled or refunded)."
        case .limitReached: return "That key is already active on the maximum number of Macs. Deactivate it on another Mac first."
        case .network: return "Couldn't reach the HeyKiki server. Check your connection and try again."
        case .server(502), .server(503): return "Can't reach the license server right now. Your key is fine; try again in a minute."
        case .server(let c): return "The license server returned an error (\(c)). Try again in a minute."
        }
    }

    /// Network trouble must not end Pro for someone who paid: only these results revoke.
    public var revokesAccess: Bool { self == .notFound || self == .inactive }
}

public enum LicenseAPI {
    public static func activateBody(key: String, deviceName: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["license_key": key, "name": deviceName])) ?? Data()
    }
    public static func validateBody(key: String, instanceID: String?) -> Data {
        var o: [String: Any] = ["license_key": key]
        if let instanceID, !instanceID.isEmpty { o["license_key_instance_id"] = instanceID }
        return (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
    }
    public static func deactivateBody(key: String, instanceID: String) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["license_key": key, "license_key_instance_id": instanceID])) ?? Data()
    }

    public struct Activation: Equatable, Sendable {
        public var instanceID: String
        public var email: String?
        public var plan: String?
        public var productID: String?
        public init(instanceID: String, email: String? = nil, plan: String? = nil, productID: String? = nil) {
            self.instanceID = instanceID; self.email = email; self.plan = plan; self.productID = productID
        }
    }

    public struct Validation: Equatable, Sendable {
        public var valid: Bool
        public var plan: String?
        public var productID: String?
        public init(valid: Bool, plan: String? = nil, productID: String? = nil) {
            self.valid = valid; self.plan = plan; self.productID = productID
        }
    }

    /// What this Mac remembers after a successful activation.
    public static func record(key: String, activation a: Activation, now: Date = Date()) -> LicenseRecord {
        let tier = PlanCatalog.resolve(productID: a.productID, metadataPlan: a.plan, entitlement: a.plan)
        return LicenseRecord(key: key, instanceID: a.instanceID, activatedAt: now, lastValidAt: now,
                             email: a.email, plan: tier.rawValue)
    }

    /// HeyKiki server reply to /api/license/activate.
    public static func parseActivation(status: Int, data: Data) -> Result<Activation, LicenseFailure> {
        if let f = failure(forStatus: status) { return .failure(f) }
        guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = o["instance_id"] as? String, !id.isEmpty else { return .failure(.server(status)) }
        return .success(Activation(instanceID: id, email: o["email"] as? String,
                                   plan: o["plan"] as? String, productID: o["product_id"] as? String))
    }

    /// HeyKiki server reply to /api/license/validate. `.success` with `valid == false` means "answered: not valid".
    /// A 403 or 404 counts only when it is the server's own `{"error":"rejected"}`: a captive portal, a proxy, a firewall
    /// or a missing deployment answers 403/404 too, and must never take a paying user's key away.
    public static func parseValidation(status: Int, data: Data) -> Result<Validation, LicenseFailure> {
        if status == 200 {
            guard let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let v = o["valid"] as? Bool else { return .failure(.server(status)) }
            return .success(Validation(valid: v, plan: o["plan"] as? String, productID: o["product_id"] as? String))
        }
        if status == 403 || status == 404 {
            let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            guard o?["error"] as? String == "rejected" else { return .failure(.server(status)) }
        }
        if let f = failure(forStatus: status) { return .failure(f) }
        return .failure(.server(status))
    }

    /// "license check unavailable" (502/503) from chat or voice: the server couldn't confirm the key just now.
    public static let checkUnavailable = "Can't reach the license server right now. Your key is fine; try again in a minute."

    static func failure(forStatus s: Int) -> LicenseFailure? {
        switch s {
        case 200, 201: return nil
        case 404: return .notFound
        case 403: return .inactive
        case 422: return .limitReached
        default: return .server(s)
        }
    }
}

// MARK: - Free-trial limits (Dodo's 7-day trial)

public enum TrialPolicy {
    public static let days = 7
    /// Natural-voice characters for someone in Dodo's trial (they entered their details and got a key).
    public static let voiceLimit = PlanCatalog.trialVoicePerMonth

    public static func endsAt(firstSeen: Date) -> Date { firstSeen.addingTimeInterval(TimeInterval(days) * 86_400) }
    public static func isTrial(firstSeen: Date, now: Date = Date()) -> Bool { now < endsAt(firstSeen: firstSeen) }
}

/// What someone who only downloaded the free app gets.
public enum FreeTier {
    /// Natural-voice characters per calendar month (resets on the 1st).
    public static let monthlyVoiceLimit = 5_000
}

/// The one licence used to test HeyKiki. Voice and AI are unlimited for this email's key only.
public enum OwnerLicense {
    /// First 16 hex characters of SHA-256 of the licence key. The key itself is not stored here.
    public static let keyID = "ab1626c12fe0202f"
    public static let email = "zainabansariii444@gmail.com"

    public static func matches(_ key: String) -> Bool {
        TrialLedger.keyID(for: key) == keyID
    }

    public static func matches(_ record: LicenseRecord) -> Bool {
        if matches(record.key) { return true }
        return record.email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == email
    }
}

public enum VoiceAllowance {
    /// May this line use Kiki's voice? Free app: 5,000 characters a month. Trial key: 10,000 for the trial. Paid key: no cap here; the server enforces the plan's daily and monthly limits.
    /// (The line that crosses a limit may finish.) There is no other voice to fall back to: over the limit Kiki is quiet.
    /// The owner test licence is unlimited.
    public static func canSpeak(licensed: Bool, inTrial: Bool, trialUsed: Int, freeUsedThisMonth: Int, unlimited: Bool = false) -> Bool {
        if unlimited { return true }
        if licensed { return !inTrial || trialUsed < TrialPolicy.voiceLimit }
        return freeUsedThisMonth < FreeTier.monthlyVoiceLimit
    }
}

/// Free-app voice usage for the current calendar month.
public struct FreeVoiceLedger: Codable, Equatable, Sendable {
    public private(set) var month = ""
    public private(set) var used = 0
    public init() {}

    public static func monthKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
    }

    public func usedThisMonth(now: Date = Date(), calendar: Calendar = .current) -> Int {
        month == Self.monthKey(now, calendar: calendar) ? used : 0
    }

    public mutating func record(_ characters: Int, now: Date = Date(), calendar: Calendar = .current) {
        let key = Self.monthKey(now, calendar: calendar)
        if month != key { month = key; used = 0 }
        used += max(0, characters)
    }
}

/// Per-key record of when a key was first seen on this Mac and how much natural voice the trial has used.
/// Keyed by a hash of the key, so deactivating and re-activating the same key does not restart the trial.
/// It is a local, soft limit (real enforcement needs the server and accounts).
public struct TrialLedger: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var firstSeen: Date
        public var used: Int
        public init(firstSeen: Date, used: Int) { self.firstSeen = firstSeen; self.used = used }
    }
    public private(set) var entries: [String: Entry] = [:]
    public init() {}

    public static func keyID(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    /// The entry for a key, created on first sight. `activatedAt` (when the key was first activated here) is the start.
    public mutating func touch(keyID: String, activatedAt: Date) -> Entry {
        if let e = entries[keyID] { return e }
        let e = Entry(firstSeen: activatedAt, used: 0)
        entries[keyID] = e
        return e
    }

    public mutating func record(keyID: String, characters: Int, activatedAt: Date) {
        var e = touch(keyID: keyID, activatedAt: activatedAt)
        e.used += max(0, characters)
        entries[keyID] = e
    }

    public mutating func set(keyID: String, firstSeen: Date, used: Int) { entries[keyID] = Entry(firstSeen: firstSeen, used: used) }
}
