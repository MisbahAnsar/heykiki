import Foundation
import NudgeCore

func fileShelfTests() {
    var shelf = FileShelf()
    check(shelf.isEmpty && shelf.count == 0, "shelf: starts empty")

    let first = shelf.add(["/tmp/a.txt", "/tmp/b.png"])
    check(first == ShelfDrop(added: 2, alreadyThere: 0, noRoom: 0), "shelf: adds files")
    check(FileShelf.describe(first) == "Kept 2 files", "shelf: describe 2 files")
    check(FileShelf.label(for: 1) == "1 file" && FileShelf.label(for: 3) == "3 files", "shelf: labels")

    let dup = shelf.add(["/tmp/A.TXT", "/tmp/c.md"])
    check(dup == ShelfDrop(added: 1, alreadyThere: 1, noRoom: 0), "shelf: case-insensitive dedupe")
    check(FileShelf.describe(dup) == "Kept 1 file", "shelf: describe 1 added")

    let allDup = shelf.add(["/tmp/a.txt"])
    check(FileShelf.describe(allDup) == "Already here", "shelf: describe duplicate")

    check(shelf.remove("/tmp/B.PNG") && shelf.count == 2, "shelf: case-insensitive remove")
    check(!shelf.remove("/tmp/missing.txt"), "shelf: remove missing returns false")

    // Limit 20
    var full = FileShelf()
    let batch = (1...22).map { "/tmp/file\($0).txt" }
    let res = full.add(batch)
    check(full.count == FileShelf.limit && res == ShelfDrop(added: 20, alreadyThere: 0, noRoom: 2), "shelf: enforces limit 20")
    check(FileShelf.describe(res) == "Kept 20, no room for 2", "shelf: describe partial no room")
    let none = full.add(["/tmp/extra.txt"])
    check(FileShelf.describe(none) == "Shelf is full (20)", "shelf: describe full")

    // forgetMissing
    let dropped = shelf.forgetMissing { $0.hasSuffix(".md") }
    check(dropped == 1 && shelf.paths == ["/tmp/c.md"], "shelf: forgetMissing keeps existing")
    shelf.clear()
    check(shelf.isEmpty, "shelf: clear empties")

    // ShelfRequest parsing
    check(ShelfRequest.parse("show my files") == .show, "shelf: parse show my files")
    check(ShelfRequest.parse("Hey Kiki, open my shelf") == .show, "shelf: parse open my shelf")
    check(ShelfRequest.parse("clear my shelf") == .clear, "shelf: parse clear my shelf")
    check(ShelfRequest.parse("hide my shelf") == .hide, "shelf: parse hide my shelf")
    check(ShelfRequest.parse("what is the weather") == nil, "shelf: parse unrelated -> nil")

    // Local preview safety: secret files are never previewed, secrets inside text are redacted
    let folder = testFolder()
    let secretFile = folder.appendingPathComponent(".env")
    let noteFile = folder.appendingPathComponent("notes.txt")
    try? "OPENAI_API_KEY=sk-proj-ABCDEFGHIJKLMNOPQRSTUV".write(to: secretFile, atomically: true, encoding: .utf8)
    try? "Hello world\ntoken = sk-proj-ABCDEFGHIJKLMNOPQRSTUV".write(to: noteFile, atomically: true, encoding: .utf8)
    check(FileShelf.localTextSnippet(at: secretFile.path) == nil, "shelf: never previews secret files")
    let snippet = FileShelf.localTextSnippet(at: noteFile.path) ?? ""
    check(snippet.contains("Hello world") && !snippet.contains("sk-proj-ABC"), "shelf: redacts secrets in local text snippet")
    check(FileShelf.isImagePath("/tmp/photo.PNG") && !FileShelf.isImagePath("/tmp/readme.md"), "shelf: image detection")
    try? FileManager.default.removeItem(at: folder)
}
