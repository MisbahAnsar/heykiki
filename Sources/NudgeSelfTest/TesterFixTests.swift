import CoreGraphics
import Foundation
import NudgeCore

/// The tester's reports and the review findings fixed with them, one function per fix.
func testerFixTests() {
    licenceTests()
}

/// Licence re-checks (M2) and the licence-server outage message.
func licenceTests() {
    let rejected = Data(#"{"error":"rejected"}"#.utf8)
    check(LicenseAPI.parseValidation(status: 404, data: rejected) == .failure(.notFound), "M2: the server's own 404 rejection counts")
    check(LicenseAPI.parseValidation(status: 403, data: rejected) == .failure(.inactive), "M2: the server's own 403 rejection counts")
    for (status, body) in [(404, "<html>Not Found</html>"), (403, "Forbidden by proxy"), (404, #"{"error":"DEPLOYMENT_NOT_FOUND"}"#), (403, "")] {
        let r = LicenseAPI.parseValidation(status: status, data: Data(body.utf8))
        check(r == .failure(.server(status)), "M2: a \(status) that isn't the server's rejection is not a verdict (\(body.prefix(20)))")
    }
    let now = Date()
    var rec = LicenseRecord(key: "pro-abcd-1234-3f9a", instanceID: "lki_1", activatedAt: now, lastValidAt: now)
    rec.rejectedAt = now
    check(!LicensePolicy.isActive(rec, now: now), "M2: a rejected key is inactive")
    check(!LicensePolicy.needsRevalidation(rec, now: now) && LicensePolicy.needsRevalidation(rec, now: now.addingTimeInterval(3601)), "M2: a rejected key is checked again within the hour")
    let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
    let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
    check((try? dec.decode(LicenseRecord.self, from: enc.encode(rec)))?.rejectedAt != nil, "M2: the key is kept, marked rejected")
    let oldFile = Data(#"{"key":"k-123456789","instanceID":"lki_1","activatedAt":"2026-01-01T00:00:00Z","lastValidAt":"2026-12-14T00:00:00Z"}"#.utf8)
    check((try? dec.decode(LicenseRecord.self, from: oldFile))?.rejectedAt == nil, "M2: licences saved by older builds still load")
    let unavailable = ServerRefusal.message(status: 502, body: Data(#"{"error":"license check unavailable"}"#.utf8))
    check(unavailable == LicenseAPI.checkUnavailable && !ServerRefusal.isLimit(unavailable), "licence outage: a friendly message, retryable")
    check(LicenseFailure.server(502).description.contains("Your key is fine"), "licence outage: Settings says the key is fine")
}
