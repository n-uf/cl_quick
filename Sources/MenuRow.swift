// MenuRow: where the menus' rows line up, and the profile menu's row with cl_quick's own blur setting. The row itself (QCProfileMenuRow)
// and the usage block (QCMenuUsageBlock) are quick_ui's; the standby rows are cl_kit's MenuRows (built in QCStatusMenu.standbyItem).

import AddressPrivacy
import AppKit
import MenuRows
import quick_ui

extension MenuRowColumns {
    /// Where a standby row's lamp and address sit in the menu bar's menu: the usage block's address x (27), the lamp 13 pt
    /// before it, in the block's lamp column.
    static let bar = MenuRowColumns(addressX: QCMenuUsageBlock.padX + QCMenuUsageBlock.textGap)
    /// And in the chat's profile menu, under the in-use row's dot and name (the lamp under the dot).
    static let chat = MenuRowColumns(markerX: QCProfileMenuRow.dotX, addressX: QCProfileMenuRow.textX)
}

extension MenuAccountRowView {
    /// The address's font in cl_quick's rows: as the block's account line and the profile menu's (11.5 pt).
    static let quickAddressFont = QCProfileMenuRow.addressFont
}

extension QCProfileMenuRow {
    convenience init(title: String, detail: String, dot: NSColor?, on: Bool, address: String?, pick: @escaping () -> Void) {
        self.init(title: title, detail: detail, dot: dot, on: on, address: address, privacy: .shared, pick: pick)
    }
}
