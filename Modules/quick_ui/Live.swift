// The UI module (Modules/quick_ui): what a view is handed in place of the app's own objects. A view here takes values and closures; where
// what a window shows changes while it is on screen, the app wraps the reading of it in a QCLive, which reads the value anew each time the
// window is drawn and says when to draw. The root of a window has the one QCLive, reads it once in its body, and hands plain values on.

import SwiftUI

/// A value read from the app as it is when a view is drawn. `follow` names what it is read from: each change there draws the view again.
public final class QCLive<Value>: ObservableObject {
    private let read: () -> Value
    private var following: [Any] = []

    public init(_ read: @escaping () -> Value) { self.read = read }

    /// The value now.
    public var value: Value { read() }

    @discardableResult
    public func follow<Source: ObservableObject>(_ source: Source) -> QCLive {
        following.append(source.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() })
        return self
    }
}
