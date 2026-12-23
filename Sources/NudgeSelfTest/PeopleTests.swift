import Foundation
import NudgeCore

/// "Sam is my flatmate, he's on 07911 123456": what Kiki keeps, when she uses it, and what never leaves the Mac.
func peopleTests() {
    peopleParseTests()
    peopleBookTests()
}

private func peopleParseTests() {
    let sam = MemoryStatement.parse("Sam is my flatmate, he's on 07911 123456")
    check(sam == MemoryStatement(kind: .person, name: "Sam", facts: ["your flatmate", "phone 07911 123456"]), "people: flatmate with a number (got \(String(describing: sam)))")
    let deck = MemoryStatement.parse("remember the deck for the Lisbon trip is in Dropbox/Trips")
    check(deck == MemoryStatement(kind: .project, name: "Deck for the Lisbon trip", facts: ["is in Dropbox/Trips"]), "people: a project (got \(String(describing: deck)))")
    check(MemoryStatement.parse("Ana's email is ana@example.com") == MemoryStatement(kind: .person, name: "Ana", facts: ["email ana@example.com"]), "people: an email")
    check(MemoryStatement.parse("Raj’s phone number is +44 7700 900123")?.facts == ["phone +44 7700 900123"], "people: a phone number")
    check(MemoryStatement.parse("My boss is called Priya")?.name == "Priya" && MemoryStatement.parse("My boss is called Priya")?.facts == ["your boss"], "people: my boss is …")
    check(MemoryStatement.parse("remember that Priya is vegetarian") == MemoryStatement(kind: .person, name: "Priya", facts: ["is vegetarian"]), "people: a fact with remember")
    check(MemoryStatement.parse("Hey Kiki, Sam Lee is my best friend and his email is sam@example.com")?.facts == ["your best friend", "email sam@example.com"], "people: two words and an email")
    check(MemoryStatement.parse("remember Sam likes my lasagne")?.facts == ["likes your lasagne"], "people: said back as yours")
    check(MemoryStatement.parse("remember our launch plan is due on Friday")?.kind == .project, "people: launch plan")
    for s in ["remember to call Sam", "note that the meeting is at 5", "I promised Sam the report by Friday", "remember what we talked about", "Sam is late",
              "this is my friend", "do you remember Sam?", "Paris is my favourite city", "That is my boss", "remember I told Priya I'd call her",
              "remember the wifi password is hunter2", "Is Sam my flatmate?", "who is Sam", "what's Sam's number", "sam is my flatmate",
              "Take a note that Ana's email is ana@example.com", "remember", "It is my turn", "Today is my birthday", "Kiki is my friend"] {
        check(MemoryStatement.parse(s) == nil, "people: not something to keep: “\(s)”")
    }
    for example in KikiExamples.groups.flatMap(\.items) {
        check(MemoryStatement.parse(example.text) == nil, "people: example “\(example.text)” isn't kept")
    }
}

private func peopleBookTests() {
    var book = PeopleMemory()
    book.add(MemoryStatement.parse("Sam is my flatmate, he's on 07911 123456")!)
    book.add(MemoryStatement.parse("remember the deck for the Lisbon trip is in Dropbox/Trips")!)
    book.add(MemoryStatement.parse("Ana's email is ana@example.com")!)
    check(book.entries.count == 3 && book.entries.first?.name == "Ana", "book: newest first")
    book.add(MemoryStatement.parse("Sam's number is 07700 900456")!)
    check(book.entries.count == 3 && book.entries.first?.facts == ["your flatmate", "phone 07700 900456"], "book: a new number replaces the old one")
    book.add(MemoryStatement.parse("Sam is my flatmate")!)
    check(book.entries.first(where: { $0.name == "Sam" })?.facts.filter { $0 == "your flatmate" }.count == 1, "book: no duplicates")

    check(book.relevant(to: "what should I get Sam for his birthday?").map(\.name) == ["Sam"], "book: a person by name")
    check(book.relevant(to: "how is the Lisbon trip coming along").map(\.name) == ["Deck for the Lisbon trip"], "book: a project by its own word")
    check(book.relevant(to: "what's the weather like").isEmpty && book.relevant(to: "how was my trip").isEmpty, "book: nothing when not mentioned")
    check(book.relevant(to: "Samantha called").isEmpty, "book: whole names only")

    let block = book.promptBlock(for: "Can Sam help with the Lisbon deck?")
    check(block.contains("Sam: the user's flatmate") && block.contains("Deck for the Lisbon trip (project): is in Dropbox/Trips"), "book: prompt block (got \(block))")
    check(!block.contains("07700") && !block.contains("phone"), "book: numbers never go in the prompt")
    check(book.promptBlock(for: "email Ana the notes").isEmpty, "book: an entry with only an email adds nothing")
    check(book.promptBlock(for: "hello").isEmpty, "book: no block when nobody is mentioned")

    check(book.answer("What's Sam's number?") == "Sam's phone is 07700 900456.", "book: number answered on this Mac")
    check(book.answer("what is Ana's email address") == "Ana's email is ana@example.com.", "book: email answered on this Mac")
    check(book.answer("what's Sam's birthday") == "I don't have Sam's birthday.", "book: says what it doesn't have")
    check(book.answer("who is Sam") == "Sam: your flatmate; phone 07700 900456.", "book: who is")
    check(book.answer("what do you know about the Lisbon trip")?.contains("is in Dropbox/Trips") == true, "book: a project")
    check(book.answer("who is Obama") == nil && book.answer("what's the time") == nil && book.answer("what's Bob's number") == nil, "book: unknown goes on to Kiki")
    check(book.email(for: "Ana") == "ana@example.com" && book.email(for: "Sam") == nil && book.email(for: "ana") == "ana@example.com", "book: address for Mail")

    let id = book.entries.first { $0.name == "Ana" }!.id
    book.remove(id: id)
    check(!book.entries.contains { $0.name == "Ana" } && book.entries.count == 2, "book: forget one")
    book.clear()
    check(book.entries.isEmpty, "book: forget all")

    var many = PeopleMemory()
    for i in 0..<(PeopleMemory.maxEntries + 5) { many.add(MemoryStatement(kind: .person, name: "Person\(i)", facts: ["your friend"])) }
    check(many.entries.count == PeopleMemory.maxEntries, "book: capped")
    let data = try? JSONEncoder().encode(book)
    check(data.flatMap { try? JSONDecoder().decode(PeopleMemory.self, from: $0) } == book, "book: saves and loads")
}
