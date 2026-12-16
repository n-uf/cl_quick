// Moved from cl_kit v26.11.9 Privacy/AddressViews.swift (AddressKeyLabel; cl_kit 26.11.10 keeps only what both apps use).

import SwiftUI
import AddressPrivacy

/// The label of a key with an address in it ("Try again as <address>"): the address is hidden until it is clicked (a click on
/// the address only shows it; a click beside it fires the key), and "hidden address" in the key's accessibility label. The
/// BlurredAddress handles its own click and cut-offs. The key's own style sets the font and colour.
public struct AddressKeyLabel: View {
    public let title: String
    public let address: String
    public var size: CGFloat
    public var blur: Bool?
    @ObservedObject private var privacy = AddressPrivacy.shared

    public init(title: String, address: String, size: CGFloat = 11.5, blur: Bool? = nil) {
        self.title = title; self.address = address; self.size = size; self.blur = blur
    }

    public var body: some View {
        HStack(spacing: 0) {
            Text(title)
            BlurredAddress(address: address, size: size, blur: blur)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + BlurredAddress.spoken(address: address, blur: blur ?? privacy.blur))
    }
}
