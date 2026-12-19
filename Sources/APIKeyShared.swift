// The app's one set of API keys: the amounts and statuses in api-spend.json (never the key), and the in-memory stand-in for
// the keys until main.swift installs the Keychain (APIKeyStore.swift), which only the running app does. A check that runs the
// whole app (the panel suite and the others that compile Sources/) therefore never touches the Keychain: it has no main.swift
// of the app's.

import Foundation

extension APIKeys {
    static let shared = APIKeys(ledger: Files.read(APIKeyLedger.self, Files.apiSpend) ?? APIKeyLedger(),
                                persist: { Files.write($0, Files.apiSpend) })
}
