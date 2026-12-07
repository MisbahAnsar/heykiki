import Foundation
import NudgeCore

func sparklePublicKeyTests() {
    check(!SparklePublicKey.isUsable(""), "sparkle key: empty is not usable")
    check(!SparklePublicKey.isUsable("REPLACE_ME"), "sparkle key: placeholder is not usable")
    check(!SparklePublicKey.isUsable("# comment\nREPLACE_ME\n"), "sparkle key: commented placeholder is not usable")
    check(!SparklePublicKey.isUsable("not-base64!!"), "sparkle key: junk is not usable")
    check(!SparklePublicKey.isUsable("c2hvcnQ="), "sparkle key: short base64 is not 32 bytes")
    // 32 zero bytes, valid shape (not a real signing key).
    let zeros = Data(repeating: 0, count: 32).base64EncodedString()
    check(SparklePublicKey.isUsable(zeros), "sparkle key: 32-byte base64 is usable")
    check(SparklePublicKey.parse("# hi\n\(zeros)\n") == zeros, "sparkle key: parse skips comments")
}
