// The app's blur setting and the views that follow it: quick_ui's views of an address take the setting (`privacy`), and these are the
// same views with cl_quick's own. The blur itself (the stand-in, the reveal gate, the setting's object) is cl_kit's AddressPrivacy.

import AddressPrivacy
import Foundation
import quick_ui

extension AddressPrivacy {
    /// Takes cl_quick's own setting (Settings ▸ General ▸ App ▸ Blur addresses; on unless turned off): as the app starts and
    /// whenever Settings changes it. The module keeps no setting of its own.
    func apply(_ s: QuickChatSettings) { apply(blur: s.blurAddresses) }
}

extension QCSentence {
    init(words: QCWords, size: CGFloat = 12.5, color: QCPaint, strongColor: QCPaint = QCColor.text, lineLimit: Int? = nil) {
        self.init(words: words, size: size, color: color, strongColor: strongColor, lineLimit: lineLimit, privacy: .shared)
    }
}
