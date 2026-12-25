// The UI module (Modules/quick_ui): the notifications a view or a helper listens to, let go with it. Whoever listens keeps one of these; its
// own end is the end of the listening, so nobody needs a `deinit` for it (which, for something of the main actor's, may not touch them).

import Foundation

final class QCObservers {
    private var tokens: [any NSObjectProtocol] = []

    /// `heard` runs on the main actor: by way of the main queue (`queue`), or, with nil, at once, for a notice AppKit posts on the main thread.
    func add(_ name: Notification.Name, of object: AnyObject?, queue: OperationQueue? = .main, _ heard: @escaping @MainActor () -> Void) {
        tokens.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: queue) { _ in MainActor.assumeIsolated(heard) })
    }

    /// The same for a notice of anyone's (at once): `heard` is told whose it is.
    func add(_ name: Notification.Name, _ heard: @escaping @MainActor (_ sender: ObjectIdentifier?) -> Void) {
        tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { n in
            let sender = (n.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { heard(sender) }
        })
    }

    func clear() {
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = []
    }

    deinit { clear() }
}
