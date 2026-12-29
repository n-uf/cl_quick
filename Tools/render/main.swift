// cl_quick_render: cl_quick's own views drawn to PNG files with sample data, for looking at a change and for the site's
// pictures. It is the whole app but Sources/main.swift, with this file and the rest of Tools/render/ in its place, built by
// scripts/build-render.sh into build/cl_quick_render. It is never part of cl_quick.app and never installed or released: what
// only a picture needs (the samples, the drawn menu, the off-screen page loads) is here, so the app doesn't carry it. What
// stays in Sources/ and Modules/quick_ui/ is what a view needs to be drawable at all: `qcRendering` and the stand-ins for a
// pointer (`qcStepHover`, `qcCornerHover`, `litStandIn`, `showForPicture`…), which the checks use too.
//
// Sample data only, and nothing is written but the picture (Files.readOnly).
//
//   --render-quick-chat OUT.png STATE   the bar or the chat window with sample data (bar, typing, notinstalled,
//                                       streaming, reading, searching (the line while a web tool runs), answer, failed,
//                                       page, page-tall, page-code, page-still (an html block's page in place, drawn
//                                       from still pictures made off screen; a tall one scrolled; ```html code), code,
//                                       code-more, code-diff (code blocks in their colours),
//                                       notsigned, thinking, full, level95; with accounts:
//                                       switch (a full week with Switch to…), switching (waiting for the sign-in),
//                                       wrong, wrong-also (another account signed in; also in use on Work),
//                                       timedout (no sign-in in 10 minutes), declined, unverified,
//                                       switched (the new chat's first line); a profile disabled in Settings: ended-disabled,
//                                       disabled-all, disabled-all-chat; incognito: ended-idle, ended-stopped,
//                                       ended-failed, ended-closed (the line under a chat that ended)); the model and
//                                       thinking controls: models3, models2 (three or two families), haiku (levels it
//                                       doesn't take), tint-fable, tint-extra, tint-max, tint-fablemax, hover-m0…m3 and
//                                       hover-t0…t5 (the pointer on a bar), hover-mprev, hover-mnext, hover-tprev,
//                                       hover-tnext (on a label's half), keys (the keys list open); the bar's usage:
//                                       usage-5h, usage-wk, usage-full, usage-no5h, and the indicator alone at twice
//                                       the size: indicator-5h, indicator-wk, indicator-no5h, indicator-full.
//                                       QC_RENDER_BUSY=1 draws it over a busy page of text; the profile menu:
//                                       profilemenu (addresses blurred), profilemenu-address (the pointer on Main's),
//                                       profilemenu-copied, profilemenu-highlight, and with each profile's standby
//                                       accounts and Add an account…: profilemenu-accounts, -accounts-lit,
//                                       -accounts-waiting (a switch waited for, the hidden note's Show row); the waiting
//                                       note: switching, switching-hidden (its × pressed: the picker's lamp waits),
//                                       switching-stale; the mic button: dictating, dictation-starting, dictation-off;
//                                       any state but the menus also in a face, STATE-black or STATE-silver, then -contrast
//                                       (as with Increase contrast on);
//                                       the camera key without Screen Recording permission: noscreenaccess (in the bar),
//                                       noscreenaccess-chat (over a chat window's field), noscreenaccess-profile (beside
//                                       the no-profile notice), noscreenaccess-stillrefused (Verify found it refused:
//                                       the muted line and Reopen cl_quick), noscreenaccess-onreopen, noscreenaccess-reopenchat (a chat under way),
//                                       noscreenaccess-reopenfailed, noscreenaccess-checking, noscreenaccess-reopening, noscreenaccess-on (Verify
//                                       found it on)
//   --render-settings OUT.png PAGE      the settings window with sample profiles: a profile (profile, profile-disabled, accounts-one,
//                                       accounts-two, accounts-switching, accounts-wrong, accounts-wrong-also,
//                                       accounts-timedout, accounts-declined, accounts-unverified, accounts-failed,
//                                       accounts-again, accounts-stopped, accounts-signedout, accounts-signing,
//                                       accounts-other, accounts-forget; Add an account…, no address: accounts-adding (the
//                                       sign-in under way), accounts-added (a new account), accounts-back (one that was on
//                                       standby), accounts-added-also (one in use on another profile too), accounts-same
//                                       (the browser signed in as the account in use)), a profile's API key card (api-key, api-key-refused,
//                                       api-key-set, api-key-always, api-key-failed, api-key-remove-failed), Add a profile (add, first, add-refused,
//                                       add-empty) and General (general, general-clash, general-off,
//                                       general-recording, general-taken, general-nbsp (⌥Space and its note), general-kept
//                                       (a ⌃Space kept from an older version, as Other…), general-fable, general-haiku,
//                                       general-nolist, general-noweb: the APP sub-page), and General ▸ CHAT with the
//                                       Instructions box in sample text (chat: the empty box;
//                                       chat-custom: the example text, the box scrolled to Custom; chat-builtin: scrolled
//                                       to Built in; chat-noweb, chat-builtin-noweb: the same with Links and search off,
//                                       so the other built-in text; chat-near: 962 characters; chat-limit: 1,000), and
//                                       General ▸ SPEECH (speech; speech-voice-off, speech-voice-ru, speech-voice-mic,
//                                       speech-voice-none, speech-voice-uk, speech-voice-gb, and speech-voice-uk-narrow /
//                                       speech-voice-gb-narrow); the Diagnostics sheet (diagnostics, diagnostics-looking,
//                                       diagnostics-end); any page also in a face, PAGE-black or PAGE-silver, then -contrast (as
//                                       with Increase contrast on), then -narrow
//   --render-menu OUT.png STATE [dark]  the menu bar menu's profile blocks in a drawn menu, light or dark (STATE: menu,
//                                       address (a click on the first profile's address), full, one, signedout,
//                                       reading, lastknown (3 h old numbers, hatched, while read again / after), recent
//                                       (12 min old), old43 (43 min old), oldday (a day old), oldfull (a full week 2 h old);
//                                       with standby rows: standby, standby-lit, standby-clicked, standby-waiting, standby2; with Add an
//                                       account… after them: add, add-lit, add-waiting, add2; reset: the week at 88% with
//                                       Use a week reset… under the bars)
//   --render-icon OUT.png               the menu bar icon at each fill (none, 12%, 46%, 68%, 88%, full with its
//                                       countdown) on a dark and a light menu bar, twice the size
//
// The status is 0 with the picture written, 1 when none was, 64 for a command line it doesn't know.

import AppKit

Files.readOnly = true          // before anything of the app is asked for

let args = CommandLine.arguments
let command = args.count >= 2 ? args[1] : ""

switch command {
case "--render-quick-chat" where args.count >= 4:
    if #available(macOS 14, *) { MainActor.assumeIsolated { QuickChatRender.write(to: args[2], state: args[3]) } }
case "--render-settings" where args.count >= 4:
    if #available(macOS 14, *) { MainActor.assumeIsolated { SettingsRender.write(to: args[2], page: args[3]) } }
case "--render-menu" where args.count >= 4:
    QCMenuRender.write(to: args[2], state: args[3], dark: args.count >= 5 && args[4] == "dark")
case "--render-icon" where args.count >= 3:
    QCStatusIconRender.write(to: args[2])
default:
    FileHandle.standardError.write(Data("""
    usage: cl_quick_render --render-quick-chat OUT.png STATE | --render-settings OUT.png PAGE | --render-menu OUT.png STATE [dark] | --render-icon OUT.png
    (the states and pages: Tools/render/main.swift)

    """.utf8))
    exit(64)
}
exit(FileManager.default.fileExists(atPath: args[2]) ? 0 : 1)
