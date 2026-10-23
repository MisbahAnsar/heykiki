import SwiftUI

/// Drop-in replacement for `@State`.
///
/// On recent SDKs `@State` is implemented as a Swift macro whose compiler plugin ships with Xcode
/// only, so it fails to build with the Command Line Tools alone. Wrapping `State` in a
/// `DynamicProperty` keeps identical semantics (SwiftUI discovers the nested `State` storage) and
/// builds with just `swift build`.
@propertyWrapper
struct LocalState<Value>: DynamicProperty {
    private var storage: State<Value>

    init(wrappedValue: Value) { storage = State(initialValue: wrappedValue) }

    var wrappedValue: Value {
        get { storage.wrappedValue }
        nonmutating set { storage.wrappedValue = newValue }
    }

    var projectedValue: Binding<Value> { storage.projectedValue }
}
