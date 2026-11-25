import Foundation
import NudgeCore

// `heykiki-hook`: the command Claude Code runs for HeyKiki's hooks (bundled in HeyKiki.app/Contents/Helpers).
// It reads the event on stdin, hands it to the running app, and prints a decision for permission requests.
// It always exits 0. Printing nothing means "no opinion", so Claude Code carries on as if HeyKiki weren't there.

let input: Data = {
    var data = Data()
    while data.count < 20_000_000, let chunk = try? FileHandle.standardInput.read(upToCount: 65_536), !chunk.isEmpty { data.append(chunk) }
    return data
}()

// macOS sets __CFBundleIdentifier for apps; shells started inside a terminal inherit that terminal's id.
if let output = ClaudeHookClient.run(payload: input, socketPath: ClaudeSocketPath.standard,
                                     terminal: ProcessInfo.processInfo.environment["__CFBundleIdentifier"]) {
    FileHandle.standardOutput.write(output)
    FileHandle.standardOutput.write(Data("\n".utf8))
}
exit(0)
