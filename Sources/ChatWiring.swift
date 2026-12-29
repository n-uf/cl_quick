// ChatWiring: the chat's bar and window (quick_ui's QuickChatRoot), handed what they show and what they do. They take values and one
// closure; this is where the app's model becomes a QCChatValue, read each time the chat is drawn, and where what a key asks (a
// QCChatAct) is done. No view is declared here.

import AddressPrivacy
import AppKit
import ClaudeAuth
import ProfileCore
import cl_ui
import quick_ui

// MARK: - The panel's own helpers: one of each, over the one chat panel

extension QuickChatPanel {
    /// The chat's panel while it is on screen.
    static var onScreen: QuickChatPanel? { NSApp.windows.lazy.compactMap { $0 as? QuickChatPanel }.first { $0.isVisible } }
}

extension QCFloat {
    /// The usage card's window, and the keys list's own.
    static let shared = QCFloat { QuickChatPanel.onScreen }
    static let keys = QCFloat { QuickChatPanel.onScreen }
}

extension QCStepTargets {
    static let shared = QCStepTargets()
}

extension QCLightboxState {
    static let shared = QCLightboxState()
}

extension QCKeys {
    /// The keys list, whose last row names the shortcut that opens cl_quick, as set in Settings ▸ General ▸ App.
    static let shared = QCKeys(float: .keys, targets: .shared, opener: {
        let s = QuickChat.shared.settings
        return s.shortcutOn ? s.shortcut.title : "Off (Settings ▸ General ▸ App)"
    })
}

enum QCCopy {
    /// Where a code block's Copy goes (the general pasteboard; a check passes its own).
    static var board = NSPasteboard.general
    static func put(_ s: String) {
        board.clearContents()
        board.setString(s, forType: .string)
    }
}

// MARK: - The chat on its model

extension QuickChatRoot {
    /// The chat on a model: it follows the model, the pictures' chips, find, the answer read aloud and "Waiting on you".
    init(model: QuickChatModel) {
        let live = QCLive { model.shown }.follow(model).follow(model.focusRouter).follow(model.anchors).follow(model.find).follow(QCSpeech.shared).follow(WaitingModel.shared)
        self.init(live: live, parts: model.parts)
    }
}

extension QCAnswerSource {
    /// An answer read as every text of an answer is, whose keys go to `act`.
    static func app(_ act: QCChatActions) -> QCAnswerSource {
        QCAnswerSource(blocks: { QuickChatMarkdown.blocks($0) }, inline: { QuickChatMarkdown.inline($0) }, pages: QCInlinePages.shared.source,
                       act: act, targets: .shared)
    }
}

extension QuickChatModel {
    var actions: QCChatActions { QCChatActions { [weak self] in self?.act($0) ?? false } }

    var parts: QCChatParts {
        let act = actions
        return QCChatParts(act: act, answers: .app(act), scroll: scroll, feed: feed, targets: .shared, card: .shared, keys: .shared, lightbox: .shared,
                           board: QCPictureBoard(types: QCImages.dataTypes, isDrag: { QCImages.isImageDrag($0) }, fieldKeeps: { QCImages.fieldKeepsDrop($0) },
                                                 pastes: { QCImages.found(in: $0, forPaste: true) != nil }),
                           privacy: .shared)
    }

    // MARK: what a key does

    /// Does what the chat asks; true when it did (or took) something.
    func act(_ a: QCChatAct) -> Bool {
        switch a {
        case .newChat: newChat()
        case .hide: hide()
        case .send: send()
        case .stop: stop()
        case .again: again()
        case .screenshot: takeScreenshot()
        case .dictate: dictate(dictation == .off)
        case .pickProfile: QCMenu.popProfiles(self)
        case .copyAnswer(let id): return turns.first { $0.id == id }.map { copyAnswer(of: $0) } ?? false
        case .copyQuestion(let id): return turns.first { $0.id == id }.map { copyQuestion(of: $0) } ?? false
        case .speak(let id): if let t = turns.first(where: { $0.id == id }) { QCSpeech.shared.toggle(id, answer: t.answer) }
        case .unqueue(let id): removeQueued(id)
        case .copy(let text): QCCopy.put(text)
        case .openPage(let html): QCHTMLPreview.shared.show(html)
        case .pick(.model, let j): if modelChoices.indices.contains(j) { choose(modelChoices[j].choice) }
        case .pick(.thinking, let j):
            let all = QuickChatThinking.allCases
            if all.indices.contains(j), thinkingSteps.contains(all[j]) { choose(all[j]) }
        case .step(.model, let by): return stepModel(by)
        case .step(.thinking, let by): return stepThinking(by)
        case .cycle(.model, let by): return cycleModel(by)
        case .cycle(.thinking, let by): return cycleThinking(by)
        case .typed(let text): field = text
        case .submit(let marked): submit(marked: marked)
        case .escape: escape()
        case .resized: fieldChanged()
        case .deleteEmpty: return removeLastImage()
        case .recall(let older): return recallMessage(older: older)
        case .focusField: focus(.input)
        case .paste(let pb): return attachFromPaste(pb)
        case .pastedText(let text): noteTextPaste(text)
        case .drop(let pb): return attachFromDrop(pb)
        case .dragOver(let on): dropTarget = on
        case .hoverAttachment(let id): if anchors.rowHover != id { anchors.rowHover = id }
        case .removeAttachment(let id): if images.contains(where: { $0.id == id }) { removeImage(id) } else { removeFile(id) }
        case .findType(let text): find.query = text
        case .findStep(let by): find.step(by)
        case .findEscape: QuickChat.shared.escape()       // Esc: the keys list first, as everywhere else, then this bar
        case .findClose: find.close()
        case .waitingOpened(let open):
            waitingListOpen = open
            if !open, waitingListCap != nil { waitingListCap = nil }     // closed: the next opening starts from the full height
        case .waitingShow(let id): WaitingModel.shared.open(id)
        case .waitingAllow(let id, let digest): WaitingModel.shared.allow(id, digest: digest)
        case .waitingDeny(let id, let digest): WaitingModel.shared.deny(id, digest: digest)
        case .waitingAsk(let id): if let r = WaitingModel.shared.row(id) { _ = askAboutWaiting(r) }
        case .waitingClear(let id): WaitingModel.shared.clear(id)          // Clear only hides (WaitingModel.clear)
        case .waitingClearAll(let ids): WaitingModel.shared.clearAll(ids)
        case .waitingSend(let id, let digest, let answers): WaitingModel.shared.send(id, digest: digest, answers: answers)
        case .waitingCopy(let text): WaitingCopy.copy(text)
        }
        return true
    }

    // MARK: what is on show

    /// The bar or the window as it is now.
    var shown: QCChatValue {
        let waiting = WaitingModel.shared
        var v = QCChatValue()
        v.face = defaults().face
        v.isWindow = isWindow
        v.waitingStrip = waiting.strip; v.waitingRows = waiting.rows; v.waitingNotice = waiting.notice; v.waitingCap = waitingListCap
        v.accountNote = accountNote; v.dictationNote = dictationNote; v.imageNote = imageNote; v.voiceNote = voiceNote
        if screenAccessNote { v.screenAccess = value(of: .noScreenAccess, answered: false) }
        v.attached = attachedValue
        v.field = fieldValue
        v.controls = controlsValue
        v.holding = holding; v.dropTarget = dropTarget
        if isWindow {
            v.header = headerValue
            v.turns = turns.enumerated().map { turnValue($1, last: $0 == turns.count - 1) }
            v.queued = queued.map(queuedValue)
            v.ended = ended?.line
            v.copied = copied; v.copiedQuestion = copiedQuestion
            v.scrollTick = scrollTick; v.followTick = followTick
            if find.isOpen {
                v.find = QCFindValue(now: { [find] in find.query }, count: find.count, steps: !find.matches.isEmpty, focus: asked(.find))
            }
            // a switch of account under way (or gone wrong) stands in place of the full limit's own notice; a limit filled since the last
            // answer is said once (the last question may have said it already)
            if allDisabled { v.notice = .problem(value(of: .noProfile, answered: false)) }
            else if switchNotice != nil { v.notice = .switching(switchValue) }
            else if blocked, turns.last?.problem != .limitFull { v.notice = .problem(value(of: .limitFull, answered: false)) }
        } else {
            if allDisabled { v.notice = .problem(value(of: .noProfile, answered: false)) }
            else if let p = barProblem { v.notice = .problem(value(of: p, answered: false)) }
            else if switchNotice != nil { v.notice = .switching(switchValue) }
            else if blocked { v.notice = .problem(value(of: .limitFull, answered: false)) }
        }
        return v
    }

    var headerValue: QCHeaderValue {
        var v = QCHeaderValue()
        if onKey { v.keyTag = APIKeyWords.tag }
        v.level = level.map { l in { l.current() } }
        return v
    }

    /// The row on the message being written: the pictures and files, and which one is lit (its card and its chip light together).
    var attachedValue: QCAttachRowValue {
        QCAttachRowValue(items: QCAttachItem.all(images: images, files: files).map { $0.shown(card: true) { [weak self] in self?.receiveDrawing($0, $1) ?? .gone } },
                         preparing: preparing, lit: anchors.lit)
    }

    /// The latest request for the keyboard at a place, for the view that serves it.
    private func asked(_ target: ChatFocusTarget) -> ChatFocusRequest { MainActor.assumeIsolated { focusRouter.request(for: target) } }

    private var fieldValue: QCFieldValue {
        var v = QCFieldValue()
        v.text = field
        v.now = { [weak self] in self?.field ?? "" }
        v.plain = { [weak self] in self.map { m in QCAnchorText.plain(m.field) { m.anchors.image(tag: $0)?.title } } ?? "" }
        v.focus = asked(.input)
        v.chips = anchors
        QCReadings.count &+= 1
        v.reading = QCReadings.count
        return v
    }

    var controlsValue: QCControlsValue {
        var v = QCControlsValue()
        let numbers = level?.current()
        if let t = target { v.profile = .init(name: t.name, share: blocked ? 100 : numbers?.binding?.p, waiting: waitingHidden) }
        // the model: a bar per family the account has
        let family = resolvedModel.family, choices = modelChoices, now = effectiveThinking
        let modelCostly = QuickChatModels.costly(family), thinkingCostly = QuickChatModels.costly(effort: now.effort)
        v.model = .init(steps: choices.map { .init(title: $0.title, label: $0.choice.title, letter: String($0.choice.title.prefix(1)),
                                                   costly: QuickChatModels.costly($0.choice)) },
                        index: choices.firstIndex { $0.choice == family }, tint: QuickChatModels.tint(own: modelCostly, other: thinkingCostly))
        // thinking: Off, then every level (short labels: "Med", "H"; Max is "M+", beside Medium's "M"); the model takes some of them
        let all = QuickChatThinking.allCases, takes = thinkingSteps
        v.thinking = .init(steps: all.map { t in
            let letter: String
            switch t { case .off: letter = "–"; case .xhigh: letter = "X"; case .max: letter = "M+"; default: letter = String(t.title.prefix(1)) }
            return .init(title: t == .off ? "Thinking off" : t.title, label: t == .medium ? "Med" : t.title, letter: letter,
                         costly: QuickChatModels.costly(effort: t.effort), takes: takes.contains(t))
        }, index: all.firstIndex(of: now), tint: QuickChatModels.tint(own: thinkingCostly, other: modelCostly))
        if let l = level, numbers?.binding != nil { v.usage = { l.current() } }
        v.canShoot = canShoot
        v.mic = dictation.micState; v.micEngine = micEngine; v.micLanguage = micLanguage; v.holdToTalk = holdToTalk
        // images or files alone are a message; so are ones still being read (they go with it)
        v.empty = field.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && images.isEmpty && files.isEmpty && preparing == 0
        v.holding = holding; v.busy = busy
        return v
    }

    /// The last turn, and the scroll tick that came with its words (QCTextFeed).
    var lastTurnShown: (turn: QCTurnValue, tick: Int)? { turns.last.map { (turnValue($0, last: true), scrollTick) } }

    private func turnValue(_ t: QuickChatTurn, last: Bool) -> QCTurnValue {
        var v = QCTurnValue(id: t.id)
        let marks = find.marks[t.id] ?? QCFindMarks()
        v.marks = marks
        v.question = t.question
        if !t.question.isEmpty {
            v.words = QCSentText.pieces(t.question, images: t.images,
                                        highlighted: marks.ranges(-1, 0).isEmpty ? nil : marks.highlighted(AttributedString(t.question), -1, 0))
            v.selectable = QCSentText.selectable(t.question)
        }
        v.attachments = QCAttachItem.sent(images: t.images, files: t.files)
        v.keyNote = t.keyNote.map { ($0.text, $0.above) }
        if t.thinkingTitle != nil { v.thought = .init(text: t.thinking, underWay: t.busy && t.answer.isEmpty, seconds: t.thinkingSeconds) }
        v.answer = t.answer
        v.blocks = t.streamed?.blocks
        v.busy = t.busy
        v.activity = t.activity
        v.finished = t.phase == .done || t.phase == .stopped
        v.footer = Self.footer(t)
        v.reading = QCSpeech.shared.reading == t.id
        // a full limit only while it is still full, on the latest turn; refused on one that has room again: Retry
        if let p = shownProblem(t) { v.problem = value(of: p, answered: !t.answer.isEmpty, last: last) } else { v.retry = retryAfterLimit(t) }
        return v
    }

    /// Who answered, and how: "Opus 5.5 · high · 7.8 s".
    private static func footer(_ t: QuickChatTurn) -> String {
        let who = t.model.isEmpty ? "Claude" : t.model
        if t.phase == .stopped { return "\(who) · stopped" }
        var parts = [who]
        if let th = t.thinkingTitle { parts.append(th.lowercased()) }
        if let sec = t.seconds { parts.append(QCFormat.seconds(sec)) }
        if t.onKey { parts.append(APIKeyWords.footer) }
        return parts.joined(separator: " · ")
    }

    private func queuedValue(_ m: QCQueuedMessage) -> QCQueuedValue {
        var v = QCQueuedValue(id: m.id)
        v.attachments = QCAttachItem.sent(images: m.images, files: m.files)
        if m.hasText { v.words = QCSentText.pieces(m.question, images: m.images) }
        v.selectable = QCSentText.selectable(m.question)
        v.note = queueHeld ? "Held · send or Retry to go on" : m.isReady ? "Queued" : "Queued · reading pictures"
        return v
    }
}

/// How many times a field's value was read (QCFieldValue.reading: each reading is another one).
private enum QCReadings { static var count = 0 }

// MARK: - Why an answer didn't come

extension QuickChatModel {
    /// A problem as the chat says it: its title, what more there is to say, and the keys that help. `answered`: something of the answer
    /// arrived; `last`: it is the latest turn's.
    func value(of problem: QuickChatProblem, answered: Bool, last: Bool = true) -> QCProblemValue {
        var title = "", more = QCWords(), keys: [QCNoticeKey] = [], detail: String?
        let retry = { [weak self] in self?.retry() ?? () }
        switch problem {
        case .notInstalled:
            title = ClaudeInstall.missing + "."
            more = QCWords("The quick chat answers through it.")
            keys = [QCNoticeKey("Install…") { NSWorkspace.shared.open(ClaudeInstall.docs) }, QCNoticeKey("Try again", ghost: true, press: retry)]
        case .notSignedIn(let name, let id):
            title = "\(name)'s Claude Code isn't signed in."
            more = QCWords("Its sign-in opens in Terminal. Then try again.")
            keys = [QCNoticeKey("Sign in…") { [weak self] in self?.signIn(id) }, QCNoticeKey("Try again", ghost: true, press: retry)]
        case .stopped(let said):
            title = "Claude Code stopped before the answer was done."
            more = QCWords(answered ? "What arrived is kept above." : "")
            detail = said
            if last { keys = [QCNoticeKey("Retry", press: retry)] }
        case .refused(let text):
            title = text
            if last { keys = [QCNoticeKey("Retry", press: retry)] }
        case .noProfile where allDisabled:
            title = QCStatusMenu.allDisabledTitle + "."
            more = QCWords("Enable one in Settings to chat on it.")
            keys = [QCNoticeKey("Open Settings") { [weak self] in self?.openSettings(ProfileStore.shared.profiles.first?.id) }]
        case .noProfile:
            title = "There's no profile to chat on yet."
            more = QCWords("Pick a Claude Code folder in Settings.")
            keys = [QCNoticeKey("Open Settings") { [weak self] in self?.openSettings(nil) }]
        case .noScreenAccess:
            title = "Screenshots need Screen Recording permission."
            more = QCWords("In Privacy & Security ▸ Screen & System Audio Recording, turn on cl_quick. If it isn't in the list, click + below the list and choose cl_quick in Applications. If it's on already, remove it with − and add it again with +. Then click Verify.")
            // the panel goes first, so the floating bar never covers the switch in System Settings
            // (the note stays: the panel comes back with it, and Verify is right there)
            keys = [QCNoticeKey("Open System Settings") { [weak self] in self?.openScreenSettings() },
                    QCNoticeKey(verifyingScreenAccess ? "Checking…" : "Verify", ghost: true, waits: verifyingScreenAccess) { [weak self] in self?.verifyScreenAccess() }]
        case .keyFailed(let text):
            title = text
            if let id = target?.profileID { keys = [QCNoticeKey("Open Settings") { [weak self] in self?.openSettings(id) }] }
            if last { keys.append(QCNoticeKey("Try again", ghost: true, press: retry)) }
        case .limitFull:
            // the window that is full, as the header shows it (never "week" by default)
            title = HeldBack.sentence(level?.current().heldBack, who: target?.name ?? "This profile")
            (more, keys) = waysOn
        }
        let lead = QCWords(title).strong
        var v = QCProblemValue(words: more.isEmpty ? lead : lead + .text(" ") + more)
        v.detail = detail
        v.keys = keys
        v.calm = problem == .noProfile && allDisabled
        // what Verify (or Reopen) found; a chat under way closes with the old copy: the key says so
        if problem == .noScreenAccess, let line = screenAccessLine {
            v.found = line.words
            if line != .reopenFailed {
                v.reopen = QCNoticeKey(reopening ? "Reopening…" : reopenLosesChat ? "Reopen cl_quick (this chat closes)" : "Reopen cl_quick", ghost: true,
                                       waits: reopening) { [weak self] in self?.reopenApp() }
            }
        }
        return v
    }

    /// The ways on from a full limit: the profile with room, the standby account, the profile's API key.
    private var waysOn: (QCWords, [QCNoticeKey]) {
        func room(_ who: String, _ used: Double?) -> String {
            used.map { "\(who) has room (\(Int($0.rounded()))% at its last answer)." } ?? "\(who) has no numbers yet."
        }
        var words: [QCWords] = [], keys: [QCNoticeKey] = []
        // (the key ⇧⌘S presses says so)
        func shortcut(_ s: SpareSeat) -> String? { spareSeat == s ? QCKeysView.spareSeat : nil }
        if let o = offer {
            words.append(QCWords(room(o.name, o.used)))
            keys.append(QCNoticeKey("Ask on \(o.name)", shortcut: shortcut(.ask(o))) { [weak self] in self?.askOnOffer() })
        }
        // a standby account shows no usage: it is offered, never described by numbers from its last time in use
        if let s = switchOffer {
            words.append(.address(s.email) + .text(" is on standby."))
            // the address blurred at rest, sharp after a click on it (a click beside it switches)
            if switchNotice == nil {
                keys.append(QCNoticeKey("Switch to ", address: s.email, after: "…", ghost: offer != nil, shortcut: shortcut(.change(s))) { [weak self] in self?.switchTo(s) })
            }
        }
        // the profile has an API key: this one chat can go on with it (one more small link, only because a key is set)
        if canUseKey {
            keys.append(QCNoticeKey(APIKeyWords.useLink, ghost: offer != nil || (switchOffer != nil && switchNotice == nil)) { [weak self] in self?.useKeyForRefusedTurn() })
        }
        return (words.dropFirst().reduce(words.first ?? QCWords()) { $0 + .text(" ") + $1 }, keys)
    }

    private func retry() { if !turns.isEmpty { again() } else { barProblem = nil; send() } }

    /// The switch under way or gone wrong; nil: none, or its waiting note is hidden by its × (the sign-in goes on; the picker's lamp and
    /// menu say so).
    var switchValue: QCSwitchValue? {
        guard let n = switchNotice, !waitingHidden else { return nil }
        switch n {
        case .waiting(let wanted):
            return QCSwitchValue(waiting: true, caution: true, words: QCWords("Waiting for the sign-in…").strong, steps: SwitchWords.steps(wanted: wanted),
                                 keys: [QCNoticeKey("Stop waiting", ghost: true) { [weak self] in self?.dropSwitch() }],
                                 hide: { [weak self] in self?.hideSwitchNote() })
        case .ended(let e):
            // amber for an add that came back on the account in use (nothing went wrong). The same switch again; after a wrong account,
            // keep the account it is on now
            let words = SwitchWords.ended(e), retry = SwitchWords.retry(e)
            let drop = { [weak self] in self?.dropSwitch() ?? () }
            let keep = SwitchWords.keep(e).map { QCNoticeKey($0.title, address: $0.address, ghost: true, press: drop) } ?? QCNoticeKey("Dismiss", ghost: true, press: drop)
            return QCSwitchValue(waiting: false, caution: e.isCaution, words: words.lead.strong + words.rest, steps: [],
                                 keys: [QCNoticeKey(retry.title, address: retry.address) { [weak self] in self?.signInAgain() }, keep], hide: {})
        }
    }
}
