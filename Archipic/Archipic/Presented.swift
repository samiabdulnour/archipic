import Foundation

/// Hands a value to a sheet or full-screen cover at the moment it opens.
///
/// Use it with `.sheet(item:)` and `.fullScreenCover(item:)`. With `isPresented:`
/// and the value kept in a separate `@State`, SwiftUI may build the new screen with
/// the value from before it was set, unless the screen underneath also uses it.
struct Presented<Value>: Identifiable {
    let id = UUID()
    /// Changing this updates the open screen; a new `Presented` would reopen it.
    var value: Value
}
