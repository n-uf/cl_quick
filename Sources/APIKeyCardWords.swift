// What the Settings card for a profile's API key is handed: the values the app keeps (APIKeys, the profile) turned into the
// UI module's values (QCAPIKeyValue). The key itself is never among them: only its masked stand-in.

import Foundation
import quick_ui

extension APIKeyUse {
    var ui: QCKeyUse {
        switch self { case .never: return .never; case .whenFull: return .whenFull; case .always: return .always }
    }
}

extension QCKeyUse {
    var use: APIKeyUse {
        switch self { case .never: return .never; case .whenFull: return .whenFull; case .always: return .always }
    }
}

extension APIKeyStatus {
    var ui: QCKeyStatus {
        switch self { case .notChecked: return .notChecked; case .works: return .works; case .failed: return .failed }
    }
}

extension APIKeyWords {
    /// The card for a profile: its stand-in (none: no key), what is known of it, how it is used, what it has cost this month.
    static func card(profile: Profile, keys: APIKeys, problem: String?, now: Date = Date()) -> QCAPIKeyValue {
        QCAPIKeyValue(profile: profile.name, mask: keys.mask(profile.id), status: keys.status(profile.id).ui,
                      use: profile.apiKeyUse.ui, spent: money(keys.spent(profile.id, now: now)), problem: problem)
    }
}
