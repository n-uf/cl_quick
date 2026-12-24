// The UI module (Modules/quick_ui): what a view is handed in place of the app's own objects. A view here takes values and closures; where
// what it shows changes while it is on screen, the app wraps the reading of it in a QCLive, which reads the value anew each time the
// view is drawn and says when to draw. The other two hand over what the app still has of its own: the icon keys it draws (QCIconKeys)
// and the parts of the panel its checks look at (QCMarks).

import SwiftUI

/// SwiftUI's colour and text by names of the module's, for the app's files that hold no view and still pass one on.
public typealias QCPaint = Color
public typealias QCText = Text

/// A value read from the app as it is when a view is drawn. `follow` names what it is read from: each change there draws the view again.
public final class QCLive<Value>: ObservableObject {
    private let read: () -> Value
    private var following: [Any] = []
    @Published private var tick = 0

    public init(_ read: @escaping () -> Value) { self.read = read }

    /// The value now.
    public var value: Value { read() }
    /// The value is about to change (or has): what shows it is drawn again.
    public func changed() { tick &+= 1 }

    @discardableResult
    public func follow<Source: ObservableObject>(_ source: Source) -> QCLive {
        following.append(source.objectWillChange.sink { [weak self] _ in self?.changed() })
        return self
    }
}

/// An icon key as a view here asks for it.
public struct QCIconKey {
    public let symbol: String
    public let help: String
    /// A 24 pt target with a smaller glyph; else 28.
    public var small = false
    public var size: CGFloat? = nil
    /// What VoiceOver says, when it should say more than the tooltip.
    public var label: String? = nil
    public var enabled = true
    public let action: () -> Void
}

/// How the app draws its icon keys (its one button for them), handed to the views here that have some.
public struct QCIconKeys {
    private let make: (QCIconKey) -> AnyView
    public init<Key: View>(_ make: @escaping (QCIconKey) -> Key) { self.make = { AnyView(make($0)) } }
    func key(_ k: QCIconKey) -> some View { make(k) }
}

/// Where a part of the panel is told by name while it is drawn, for the checks: its frame, and that it went. (`owner`: the view that
/// told it, so one that goes doesn't take the word of the one that replaced it.)
public struct QCMarks {
    let put: (String, CGRect, UUID) -> Void
    let drop: (String, UUID) -> Void
    public init(put: @escaping (String, CGRect, UUID) -> Void, drop: @escaping (String, UUID) -> Void) { self.put = put; self.drop = drop }
}

private struct QCMarked: ViewModifier {
    let key: String
    let marks: QCMarks
    @State private var token = UUID()
    @Environment(\.qcRendering) private var rendering
    func body(content: Content) -> some View {
        content.background(rendering ? nil : GeometryReader { g in
            Color.clear
                .onAppear { marks.put(key, g.frame(in: .global), token) }
                .onChange(of: g.frame(in: .global)) { marks.put(key, $0, token) }
                .onDisappear { marks.drop(key, token) }
        })
    }
}

extension View {
    /// This view's frame is told to `marks` under `key` while it is drawn (not in a picture).
    func qcMarked(_ key: String, _ marks: QCMarks) -> some View { modifier(QCMarked(key: key, marks: marks)) }
}
