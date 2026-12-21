// AddressClickReveal: the click rule for a hidden address in a menu row. In a menu the pointer on an address, or the row
// lit by the arrow keys, shows nothing but a pointing hand over the address; a click on a blurred address shows it (and the
// menu stays open), and it is blurred again when the pointer leaves the address, when the menu closes, or when the pointer is
// cut off (AddressPrivacy.hoverEnded). It is the kit's AddressRevealGate, the same rule as the chat panel's and Settings'.
// A click on an address that is readable already (a second click, or the blur turned off), or anywhere else on the row, is
// the row's own click. The row asks this struct; it draws and acts itself.

import AddressPrivacy
import AppKit

public struct AddressClickReveal {
    private var gate: AddressRevealGate
    private let counter: () -> Int
    private var handSet = false

    /// `counter`: AddressPrivacy's count of cut-off pointers (`hoverEnded`), as the app reads it (the module names no
    /// singleton); a change of it ends a reveal.
    public init(counter: @escaping () -> Int) {
        self.counter = counter
        gate = AddressRevealGate(seen: counter())
    }

    /// A click has shown the address, and nothing has cut it off since.
    public var on: Bool { gate.isOn(at: counter()) }

    /// The pointer is at the row: `over` the address or not. Leaving the address ends a reveal; true when the reveal
    /// ended by this (the row redraws).
    @discardableResult
    public mutating func pointer(over: Bool) -> Bool {
        guard !over, on else { return false }
        gate.pointerLeft()
        return true
    }

    /// A click, with `onAddress` saying whether it is on the address. A blurred address that is not shown yet is shown by it
    /// (true: the click is used up, the row does nothing else). Anything else (a readable address, a click beside it, the
    /// blur off) is false: the row does what it does.
    public mutating func click(onAddress: Bool, blurred: Bool) -> Bool {
        guard onAddress, blurred, !on else { return false }
        gate.click(counter: counter())
        return true
    }

    /// The menu closed or the row left its window: the reveal ends.
    public mutating func reset() { gate.reset() }

    /// The pointing hand over a blurred address (the one hint of the click). AppKit sets it for as long as the pointer stays
    /// over the address; leaving puts the arrow back. Whether a menu's window honours it is AppKit's: it was never seen
    /// here in a real menu.
    public mutating func hand(_ on: Bool) {
        if on { NSCursor.pointingHand.set(); handSet = true }
        else if handSet { NSCursor.arrow.set(); handSet = false }
    }
    /// Whether this row has put the hand over the pointer (checks read it).
    public var handShown: Bool { handSet }
}
