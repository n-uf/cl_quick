# Changelog

All notable changes to cl_quick are listed here, newest first. Calendar versions, `YY.M.R` (see README ▸ Versioning).

## Unreleased

- **Thinking offers no Off on a model that can't turn it off.** Claude Code says for each model whether its thinking can be turned off.
  Where it can't, Off's bar in the chat keeps its place, faint and inert, so nothing in the row moves, and Settings doesn't list it.
  A saved Off runs as the lowest effort the model takes, and stays saved for the models that take Off.
- **Internal: the shared parts come from cl_kit 26.12.7, cl_ui 26.12.3 and agent-usage 0.4.0.** The update check keeps nothing on disk
  and takes a capped answer from GitHub alone (cl_kit's SafeNet); Diagnostics' reports are cleaned by a new redactor without regular
  expressions; words reach 4.5:1 contrast on every face without Increase contrast; and switches and keys stay put when pressed. The
  usage library cl_quick builds in still holds none of the calls that would take a sign-in's token. In the menus, an account's address
  you clicked to read is hidden again as soon as the highlight leaves its row.
- **Links and search is off by default, and turns off for the rest of a chat once local context enters it.** Fresh installs, and settings
  files without `webLinks`, start with it off. **If you have cl_quick already and your settings file says `"webLinks": true`, it stays on
  until you turn it off** in Settings ▸ General ▸ Chat ▸ Links and search. Even when it is on, a chat loses `WebFetch` and `WebSearch` once a
  file, a picture or screenshot, or several lines of text (pasted, dropped, or from a `cl-quick://ask` link or the Services entry) enter it,
  and only a new chat has them again. The chat goes on: a running `claude` that has the tools is replaced by one without them before the
  message goes, and the earlier messages go along. A draft, a queued message, a question asked again on another profile or account, and one
  brought back with ↑ keep the mark in the new chat too. One line with a line break at its end (a copied cell or link) is not several lines.
- **A profile can be disabled.** Settings ▸ the profile ▸ **Enabled**: off, cl_quick leaves it out of the menus, the picker, the ways on from
  a full limit, Waiting on you and the usage reads, and keeps all it has (folder, sign-in, accounts, API key, settings) for when it is on
  again. An answer on its way comes whole first; then the chat goes on with the first enabled profile. cl_audit and Claude Code aren't
  affected.
- **Code has colours.** A code block shows its keywords, strings, comments and the rest in colours of their own, while it streams in too:
  Swift, TypeScript and JavaScript, Python, Rust, Go, shell, JSON, HTML and XML, CSS and SQL. In a `diff` or `patch` block added lines are
  green, removed ones red. A block in another language, with none named, or over 32 KB stays plain. Copy and Find are as before.
- **⇧⌘S goes on with a spare seat.** When a limit is full and the chat offers a free way on (**Ask on …** another profile, or **Switch to
  …** a standby account), ⇧⌘S presses the first one; the key shows it. With none offered it does nothing.
- **Diagnostics…** in Settings ▸ General ▸ App says what cl_quick finds on this Mac: Claude Code and its version, your profiles and their
  sign-ins, the readings shared with cl_audit, Waiting on you's helper, voice input. **Copy Report** and **Save Report…** give a text you
  can send: addresses, account ids, keys, your folders, your name and your profiles' names are taken out. It only looks.
- **Internal: `quick_ui` and `cl_speech` are built in the Swift 6 mode,** and a root `Package.swift` opens them in an editor (`scripts/package.sh`
  builds it). The app itself is built by `build.sh` as before.
- **Internal: cl_quick starts without WebKit and PDFKit.** What shows an HTML page is a plug-in inside the app now, loaded when a page is first
  shown; pages look and are sealed off as before. If the plug-in is missing, or others could have written to it, no page is
  shown.
- **A long chat streams as quickly as a new one.** The chat draws only the messages in view, and only the end of the answer as it grows. The
  longer the chat was, the longer each new word used to take.
- **The panel opens where you last put it, on each display.** cl_quick remembers its place and size for every display and resolution, also
  after a restart. Unplug a display and the panel moves to its place on the one that is left; plug it in again and it goes back.
- **A request that changed while you pressed Allow or Deny always says so.** Now and then it said the request had already closed.
- **cl_quick and cl_audit show the same numbers, and Claude Code is asked once for both.** With both on one Mac, cl_quick's menu, icon
  and Settings show cl_audit's reading of the same account when it is the more recent one, with the time cl_audit took it, and ask
  nothing while it is recent enough. So an empty answer from Claude Code no longer leaves cl_quick with hours-old numbers beside
  cl_audit's from three minutes ago: the recent ones show, and the line under them still says that Claude Code had none. cl_audit can
  read cl_quick's in turn (it needs a version that does; until then each works by itself as before).
  - What is shared is one small file per account in each app's own folder: shares used, reset times and when they were read, under a key
    that names nobody. cl_quick only reads cl_audit's, never touches a sign-in or a token, and doesn't need cl_audit at all.
  - Only numbers that are certainly one account's are shared. A chat still decides by what Claude Code told cl_quick itself, so nothing
    cl_audit wrote can move a chat to your API key.
  - `levels.json` is written as before: an older cl_quick reads it unchanged.
- **Remove… stops everything first and says what stayed.** It ends the reads and any `claude` under way, turns off Waiting on you and Open
  at login, deletes each profile's API key, then moves the folder to the Trash. What can't be removed is named, one by one, with **Try
  Again**. Before, Waiting on you's entries stayed in Claude Code's settings, and a read that ended late could make the folder again.
- **A 5-hour limit that hasn't started shows as 0%, and a plan without one loses its old number,** also when Claude Code leaves the window
  out of its answer.
- **A chat gets your limits sooner.** When it asks Claude Code for them, it no longer also asks for the part it never shows,
  which took Claude Code a few seconds to work out.
- **A sign-in you stopped no longer leaves a stuck Terminal window behind, or gets in the way of the next one.** If you use
  cl_audit too, update both: until you do, the older one can refuse a sign-in while the newer one is signing in. (cl_kit
  26.12.5.)
- **Dictation no longer starts after you have stopped it.** When the Mac was busy, a quick second ⌘D or click, hiding the
  chat, a new chat or letting go of a held ⌘D could still be followed by the microphone starting.
- **"New text below" also shows when the answer grows only on its last line.** Scrolled up, you now see it as soon as words
  arrive, not only once the answer takes another line.
- **A long answer is less work for your Mac while it streams in.** Its text is read once as it arrives, not from the start again at every
  few words, and only the part that grows is drawn again. Short chats draw new words up to 45 times a second (20 before); a very long
  chat still leaves room for your keys between two drawings.
- **Settings is easier to use from the keyboard and with Increase contrast.** Every control shows a ring while it has the keyboard, and
  the panels get stronger outlines and words when macOS asks for more contrast. (cl_ui 26.12.2.)

- **The numbers refresh in the background, about every 13 minutes, so the icon stays out of amber.** Until now a read started
  only when you opened the menu (or a chat answered), so after half an hour without either the icon turned amber with old
  numbers even though reads work. While cl_quick runs, each signed-in profile whose numbers are 13 minutes old or more (or
  missing) is read in the background, one profile after the other, through the same short `claude` ask as the menu's (40
  seconds' wait, `get_usage` only, nothing to a model). Numbers a chat answer or a menu read brought count, so no read then.
  After a read that brought no numbers the next one is 13 minutes after that try began, whatever the last tries ended with
  (the menu's own wait after such reads, 3 to 15 minutes, is as before and never holds a background read back). The first look is
  a minute after launch; nothing is read while the Mac sleeps, and after a wake it waits 30 seconds for the network and
  looks once. The icon and an open menu follow it as they follow a menu-started read, and the menu does not change size.
  No setting, no new words.

- **Numbers count as old, and turn amber, after 15 minutes, not 30.** The menu's amber age and hatched bars, the menu bar
  icon's triangle, Settings' uncoloured limit bars and the chat's old look all follow that one value. What the chat acts on
  (5 minutes) is unchanged.

- **The menu says why a usage read got no numbers, and waits longer when there are none.** Old numbers read "Numbers
  from 21:11 · Claude Code had no new numbers" when Claude Code answered with no numbers (why it had none cl_quick can't
  tell), "· no answer from Claude Code" when it gave none in time, and still "· the last read failed" for anything else
  (not signed in, Claude Code failed). Under numbers that are still recent the muted line says the same ("Claude Code had no
  new numbers", "No answer from Claude Code", "Last refresh failed"). The reason is kept in memory only. A read waits 40
  seconds for Claude Code (was 25), so a slow but good answer is no longer cut off, and after reads that bring no numbers or
  no answer in time the next read for that profile waits longer: 3, 6, 12, then 15 minutes, back to 3 as soon as numbers come.

- **A profile can have an API key, so a chat can go on when the plan's limit is full.** Settings ▸ a profile ▸ **API key**
  (under Accounts): with no key it is one compact row, and **Add key** opens the paste field in place; paste a Console key and
  press **Add key**; the card then shows only its start and last 4 characters
  (`sk-ant-…4f2a`), whether it has worked ("Not checked yet · it's checked with the first chat that uses it", "Checked:
  works", "The key didn't work"), **Remove**, and **Use it**: **Never**, **When the plan's limit is full** (the default) or
  **Always**. When the plan's limit is full and no other profile or standby account can take the chat (no Ask on … and no
  Switch to … is offered), the chat no longer stops: it goes on with the key; when one is offered, the usual stop shows it,
  with **Use the API key** beside it. On the key the chat asks the same question again
  with the chat so far sent along, under "Your plan's 5-hour limit is full. This chat goes on with the API key." (or "weekly
  limit"), and stays on the key until it ends. With **Never** the stop stays and gets one more small key, **Use the API key**,
  for that one chat. With **Always** every chat on the profile runs on the key from its first message, with "This chat runs on
  the API key, as set for Main in Settings." above it. A chat on the key has an "API key" tag in its header and "· API key" in
  each answer's footer. If Claude Code refuses the key the chat says "The API key didn't work. Check it in Settings." and the
  card says "The key didn't work". The card also shows "Spent on this key through cl_quick: $12.40 this month" (cl_quick
  counts only its own chats, so the Console's figure can be higher), and the menu bar shows "API key · $12.40 this month"
  under the profile's usage, only while a key is set. The key is kept in cl_quick's own Keychain entry ("cl_quick API key", one
  per profile), never in a file, a log or the chat, and goes only to the `claude` of a chat that runs on it; removing the key,
  the profile, or cl_quick's data deletes it. cl_quick still reads nothing from Claude Code's own Keychain items: the lint now
  allows exactly one file to touch the Keychain, for exactly that entry, and fails on a second file, another service, a
  search of the Keychain or the security tool. The shared library (cl_kit) is unchanged, so cl_audit is not affected.

- **A hidden address now shows on a click, not when the pointer is on it.** Resting on it shows nothing but a pointing hand; a
  click shows it, and a second click, the pointer leaving, the window losing focus or closing hides it again. In a key like
  "Switch to <address>…" or "Try again as <address>" a click on the address only shows it, and a click beside it presses the
  key. The switch question's address works the same way, and so do the menus' rows (below). Settings ▸ General ▸ App says
  "Account addresses stay blurred until you click one." (cl_kit 26.12.4.)

- **In the menus too, a hidden address shows on a click, not when you point at it or highlight its row.** In the menu bar menu
  (the account in use and each standby row) and the chat's profile menu, pointing at a blurred address, or moving to its row
  with the arrow keys, shows nothing (the pointing hand over the address, where the menu allows it). A click on the address
  shows it and the menu stays open; it blurs again when the pointer leaves the address or the menu closes. A click on an
  address that already reads, or anywhere else on the row, does what it did (opens the quick chat; asks to switch the
  account), and so do Return and VoiceOver's press. The copy button next to the account in use's address copies without
  showing it. The standby rows look, size and sound as before. With Blur addresses off nothing changes.

- **Switching to or adding the Team seat of an account no longer loses its personal plan from standby, Try again on an add asks
  before it stops another profile's sign-in (and about any sign-in that began while it asked), and Sign in again stays a
  sign-in again when the account was only known by its address.**

- **Add an account… no longer asks for an address: one click starts Claude Code's sign-in, and whoever signs in in the browser
  is the account added.** The address only ever pre-filled Claude Code's login page; the account claude.ai is signed in to in
  the browser was the one authorised anyway. While it waits, the amber note says "Adding an account to Main." with the three
  steps (finish the sign-in, "Logged in as" at the bottom of the page is the account that gets added, use Switch account there
  to add another) and Show Terminal and Stop. It ends with "Added kim@example.org. It's in use now; alex@example.com is on
  standby.", or "kim@example.org is in use again" for an account that was on standby here (no second row), or the line for an
  account in use on another profile too; if the browser signed in as the account already in use (the same seat: account and
  organisation, so a personal plan and a Team seat on one address are two), an amber note says so and offers Try again. The menu
  bar's and the chat's Add an account… open Settings on the profile with the sign-in already under way. A folder with nobody
  signed in goes the same way, so its note says who came in. The profile's tile says "adding…" while it waits. When another
  profile's sign-in is waiting in the browser, the key asks first (that sign-in stops; one sign-in runs at a time); otherwise
  it is one click. The note names the earlier account as on standby only when the profile's list really holds it: an account
  Terminal moved the folder to is noted first, and a Team seat added beside a personal plan whose entry knew no seat keeps
  both seats. Switch… on a standby account and Sign in again… are as before (the address is pre-filled, with the question and
  the wrong-account note).

- **The chat field checks spelling as you type.** A misspelled word is underlined in red, in whatever language macOS finds you
  are writing in (one of the spelling languages set in System Settings); a right-click on it offers corrections. Nothing you
  type is ever changed by itself, and picture chips and words still being dictated are never underlined. Learn Spelling in
  that menu is macOS's own: it adds the word to your Mac's dictionary, only when you choose it.

- **Fixed: turning macOS Dictation off in the same instant it was starting no longer lets it start anyway.**

- **Settings ▸ General: a third page, SPEECH, holds everything about talking to the chat.** The track under the tiles now
  reads APP | CHAT | SPEECH. **Dictation** (Shows text first / Sends at once), **Hold to talk** and **Voice input** (with its
  language pop-up and notes) move there as they were; nothing changes in how they work. APP keeps Shortcut, Blur addresses,
  Open at login and Updates; CHAT keeps Model, Thinking, Links and search and Instructions. The strip for cl_quick's own data
  stays under all three pages, and the window keeps its height.

- **Voice: the speech engines (listen and speak) move into their own module, cl_speech; nothing you see or hear changes.**

- **Pace: the maths now comes from cl_kit 26.12.3 (ProfileCore `Pace`); nothing you see or hear changes.**

- **Usage menu: a thin bar above each limit shows how much of its window has passed, and a chip next to each limit's name says
  whether you are ahead of pace.** The 5-hour and Week rows get a 3 pt bar 3 pt above the used bar (a window counts from one
  reset to the next), and right after the limit's name a chip: "ahead of pace" (red) when you have used 10 points more than time
  has passed, "on pace" (grey), or "room to spare" (green), the same words, limits and look as cl_audit. The name column holds the
  widest name and the widest chip in every row, so the bars line up and the menu keeps its width (about 390 pt). No chip for a
  window that has just reset (its bar is empty); neither bar nor chip for a limit with no known reset time, or numbers that are
  no longer fresh (and no chip at 100%, where the bar stays). VoiceOver reads the share of the window gone and the pace for each row.

- **Usage menu and menu bar icon: numbers more than 15 minutes old say so, as in cl_audit.** Up to 15 minutes the menu looks
  as before and a muted line says when it was read ("Updated 14:02 · 12 min ago"), plus "Last refresh failed" when the last
  try got no answer. Past 15 minutes the header shows the age in amber ("43 min old", "14 h old", "1 d old"), the bars are
  hatched with dimmed percentages, the pace bar and chip go, and one amber line says "Numbers from 14:02 · the last read
  failed" (or "reading now…"). A full limit reads "Week full · 2 h 10 min old". The menu does not change height when an
  answer arrives. In the menu bar an amber warning triangle replaces the chat bubble with the age beside it ("43m", "3h",
  "2d"), and VoiceOver says "43 min old". Nothing acts on numbers more than 5 minutes old (no full-limit notice, no Ask on …
  or switch offer); the 15 minutes only change how they look. Settings' limit bars lose their colours at the same 15 minutes.

- **Waiting on you: Open on a Claude app session goes to that session in the Claude app.** It used to bring the app forward on
  whatever it showed. If the app doesn't have the session, or it is archived there, the app still comes forward and a short note
  says which.

- **Waiting on you: the open list is never empty while sessions wait.** When nothing needs you, the list shows the finished,
  paused and failed sessions (their chips lit) under the line "Nothing needs you", instead of looking empty. With an ask or a
  question waiting it is as before: only those, the finished ones behind their chip. An ask that arrives while the finished
  rows show is added on top and nothing moves; a chip you click stays as you set it until the list closes. **Clear all** shows
  only while a finished, paused or failed session is listed, and clears only those (never an ask or a question).

- **Waiting on you: answer a session's question from the list (Terminal sessions only).** With Waiting on you on, a question
  Claude asks in a Terminal session opens in its row as a form: the choices with their descriptions (round marks for one answer,
  square for several), "Or type your own answer…" always there, and, when you have the keyboard, **1** to **4** to pick (the
  session's own numbers) and **Tab** for the next question; a question you have answered folds to one line with a tick. **Send**
  (the key, or **⌘↩**) stays dimmed until every question has an answer, and the line under the choices says exactly what goes
  and that it cannot be taken back ("Sends “SQLite” to the session. Claude continues with it; it cannot be taken back."). Nothing
  is sent by picking. In the typed field Return makes a new line (line breaks go as spaces: an answer is one line), **⌘↩** sends and
  **Esc** leaves the field first. After Send the row says Sending…, then Answered (green) and goes a few seconds later; if you
  answered in the session first it says Answered in the session. A session in the Claude app, a question cl_quick can't answer,
  or a wait that ran out keeps Open and has **Copy question** (the question and its options as plain text, written to the
  clipboard only when you click it or press **C**). This ends the old promise that cl_quick never answers a question: it
  answers only when you press Send, only for a question shown whole, and the one-time Allow in Settings now says so. Questions
  are listed only while Waiting on you is on for the profile; turning it off stops cl_quick asking for them, and the small
  script an earlier version kept in cl_quick's own folder for answering is brought up to date the next time cl_quick looks.
- **Waiting on you: Allow and Deny from the keyboard.** While the list has the keyboard, **⌘↩** allows and **⌘⌫** denies the
  chosen request, only once its row is opened and every line of it is on screen (the rule a click on Allow already has); before
  that the key does nothing but say in one quiet line under the box: "Read it all first. Allow and Deny work once every line is
  shown." **S** shows all the lines of the opened request; **⌫** clears a finished or failed row (never a request or a question).
  A request with a warning tag (force push, deleting files) needs ⌘↩ **held** for 0.6 s, with a fill running across Allow; letting
  go early cancels it. Return still opens the session and never allows; no letter allows or denies; a held key does not repeat;
  and a key is for the request drawn when it was pressed (a request that changed, or a row that moved, never takes it). The chosen
  row shows the keys that work right now on its own keys, and a hint line under the list names only those.
- **Hold to talk.** A new switch in Settings ▸ General ▸ App (**Hold to talk**, off until you choose it): hold ⌘D to talk, and
  letting go sends. A tap on ⌘D still starts and stops voice input as before; a press held for about a third of a second
  becomes hold-to-talk. While you hold, the line under the field says "Listening · let go to send · Esc cancels", the Send key
  reads "Release to send" and the field gets a lit edge. Letting go sends what the field holds, but only if something new was
  said during that hold (otherwise "Heard nothing. Nothing was sent." and your draft stays); Esc drops what you said and puts the
  field back as it was ("Cancelled. Nothing was sent."); other keys do nothing while you hold; the chat losing the keyboard
  cancels and never sends. Both ways of listening deliver their last words before it sends. With the switch on, the mic's
  tooltip says "hold to talk".
- **A fixed language for voice input.** Settings ▸ General ▸ Chat ▸ Voice input has a pop-up beside the three keys (the page
  is no taller): **Follow keyboard**, as before, or a language picked from "On this Mac" (the languages Apple's recognizer
  supports on the Mac; one that isn't installed yet says "downloads first", and a language with several regions opens a short
  menu of them) or from "macOS Dictation" (the languages On this Mac lacks; picking one makes cl_quick use Dictation for it).
  The keys still decide the engine: with On this Mac chosen the Dictation list is dimmed; Automatic uses Dictation for a
  language that isn't installed yet this time and asks Apple to download it; On this Mac installs it first and waits. Dictation
  speaks the language it is set to in System Settings, which cl_quick can't change: when that is another language than the one
  chosen, the line under the keys says so ("Dictation is set to English (UK), not Ukrainian."), with a link to that setting. With a
  fixed language the mic carries its two-letter code (a small dot after it when that language goes to Dictation), its tooltip
  says it in full, and while it listens the line under the field names the language and the engine.
- **Waiting on you: an ask lasts as long as its dialog.** An ask in Waiting on you now stays answerable for as long as Claude
  Code's own dialog is open (up to an hour); sessions started before the update keep their old limit until restarted.
- **Internal: the look comes from cl_ui.** cl_quick now builds the shared look (the faces, keys, wells, switches, settings rows and
  cards, and the level colours) from [cl_ui](https://github.com/n-uf/cl_ui) v26.12.0, vendored by tag like cl_kit, instead of its
  own copies; nothing is meant to look or work differently (the recessed tracks and wells of the Std face take cl_ui's lip fix: a
  shade of 9/255 or less inside them). The checks and CI now confirm each vendored copy against its tag.
- **Waiting on you, after the review.** Allow is live only once the row is opened and its whole request is on screen, for every
  permission row (the row's own line is cut at about 45 characters, so a command that ends "npm publish" past the cut used to get
  a live Allow). A value that runs code (`$(…)`, a backtick, `<(`, `;`, `|`, `&`, `${`) is never masked, so what runs is what is
  read (`GITHUB_TOKEN="$(… | sh)"` was shown as `GITHUB_TOKEN=••••••`); when something was masked, the opened row says in one plain line
  that part of it is hidden. Open finds the Terminal tab: the separator in its list scripts is made by its code outside the `tell`
  (inside it, a bare `tab` is the terminal's class). The row carries the digest it shows and Allow and Deny hand it back; a notice
  (why a key couldn't do its job) is drawn as one quiet line under the strip and clears itself. Profiles on one Claude folder share
  one log, one ask folder, one listener and one pair of entries (keyed by the folder's real path); turning one off leaves them to
  the other, and an undo after a refused install never removes entries another profile relies on. The switch flipped off while the
  Allow is open cancels it; removing a profile turns it off first; the settings backups keep the newest three per folder and kind;
  a turn-on that finishes after quit starts no listener; a transcript is read only as a real file under the real
  `<Claude folder>/projects/` (links resolved). Round two: no answer goes without the digest the view drew (a row no longer on
  screen is refused with a notice); a value with a call, a redirection or a line break in it (`api_key=eval(atob('…'))`) is
  code and is never masked; while one profile on a Claude folder is turning it on or off, the same change by another profile on
  that folder is refused in plain words; and the record of which profiles have it on isn't pruned while the profile list is empty.
- **Waiting on you, the logic (the views are the UI module's).** cl_kit v26.12.0 is vendored (`Waiting.Ask`). Per profile,
  Settings ▸ the profile ▸ In the chat has one switch, **Waiting on you**. Flipped on, it asks once (Cancel / Allow, a
  collapsed Details, in plain words) and only then adds two small entries to that profile's Claude Code settings, through the
  kit's own writer with a backup of the file as it was (kept in cl_quick's folder): one notes when a session waits, finishes or
  fails (the kit's shared Waiting entries, with cl_quick's own helper and log), one hands a permission request to cl_quick
  while it runs and waits for your answer (the kit's `Waiting.Ask`). Off, it removes the second only; the first only writes a
  short line to a small file and does nothing once cl_quick is gone. Refused, in plain words and with nothing written, for
  a Claude Code older than 2.1.326, for settings that switch add-ons off (also an administrator's), and for a settings file
  that can't be changed safely (a link, not valid). The listener runs while cl_quick runs and a profile's switch is on; if
  cl_quick isn't running, or you don't answer, Claude Code asks you in the session as usual. **`WaitingModel`** merges each
  profile's sessions that wait (a permission, a question, a finished turn, a paused one, a failed one) with the pending
  requests into rows, by session (and process): a terminal session's permission with its request is **one** row with Allow and
  Deny (its board row, told some 6 s later, is not a second); every row has Open; the longest waiting comes first; the strip
  counts what needs you (a permission or a question) and everything waiting. A row's line and detail come from the request
  itself (the command, or the tool and the file; every field, whole; Claude's own one-line description; the folder and the
  mode), a question's text and a finished turn's last words from the session's transcript (its tail, in memory, capped, never
  kept), secrets masked as best effort (tokens, keys, `password=`, a bearer header, a URL's password, a private key), and a
  plain danger word for `rm -r` (Deletes files), `push --force` or `-f` (Force push), `sudo`, a download piped to a shell,
  `chmod -R` and `dd of=`. **Allow and Deny** answer with the digest of the request the row showed (never one that changed
  after), go to "sending" and "sent" (never "Allowed"), and the row leaves when the request ends, whatever the end word.
  **Open** brings the Terminal or iTerm window forward whose tab's tty is the session's (the tty is compared in cl_quick, from
  the terminal's own list; one tab is then selected), the Claude app as an app, and for anything else says so quietly; macOS
  asks once for permission to control the terminal, the first time Open is pressed on a terminal session, and a "no" is said
  in plain words with the terminal still brought forward. **Ask Claude** puts the row's context into the chat as a quoted block
  (masked) with a ready question ("What does this do? Is it safe?", "Help me answer") and sends it through the chat's own
  account and model; with a draft in the field it only adds the block to it. Request text lives in memory only: the kit's
  helper keeps a request in a private file in cl_quick's folder while it waits and removes it when it ends.
- **Voice input trial: Apple's on-device speech-to-text, with Dictation as the fallback.** The mic button (and ⌘D) now picks its
  engine each time it starts. On macOS 26 and later, when the current keyboard's language (else the first preferred language)
  is one SpeechTranscriber supports and its language assets are installed, your words are turned into text on this Mac by
  SpeechTranscriber (SpeechAnalyzer): they show at the caret as provisional text, replaced in place as you speak, and become
  plain text as each phrase ends; text after the caret and picture chips stay where they are. If the language is supported but
  its assets aren't installed yet, macOS Dictation is used this time and the assets are asked for in the background (Apple's
  own, system-managed; cl_quick never bundles or downloads a speech model). With an older macOS, an unsupported language
  (Russian, Ukrainian), no microphone permission, no audio input or any error, macOS Dictation works exactly as before.
  Stops on the mic button, ⌘D, Esc (the first Esc ends it, the next hides the chat), hiding, Send, a new chat, or the chat
  losing the keyboard; the words so far stay in the field, and a stop of yours (the button, ⌘D, Return, Send) waits up to half
  a second for the last words, so Return and Send keep them. A start that hasn't begun listening after 10 seconds gives way
  to Dictation (the time macOS's microphone question is up doesn't count). The microphone question appears the first time, with "cl_quick listens only while the mic
  button is on, to turn your words into text on this Mac." Audio and text live in memory only: nothing is written to disk. The
  mic keeps today's look and words with SpeechTranscriber; when the next start would use Dictation it carries a tiny muted dot
  at its lower-right corner, and its tooltip and VoiceOver label say "Dictation (macOS)" (tooltip: "Dictation (macOS) · ⌘D");
  while SpeechTranscriber starts the tooltip says "Starting…". **Settings ▸ General ▸ Chat has a Voice input row** to choose
  and compare: **Automatic** (the default: on this Mac when it can, else macOS Dictation), **On this Mac** (installs the
  language first when it is missing, and waits for it) and **macOS Dictation** (as before). With "On this Mac" chosen and no
  way to run it (macOS before 26, a language it doesn't support such as Russian, the microphone not allowed) the row says so
  in one quiet line under the choices (shown only then, so the Chat page keeps its height; each choice's tooltip says what it
  does), for example "Not available for Russian on this Mac. Using macOS Dictation.", and macOS Dictation is
  used. The choice is saved with the other settings; no command or hidden switch is involved. Developer ID builds carry the
  audio-input entitlement (`Signing/cl_quick.entitlements`).
- **A picture has its chip in the text.** A picture pasted, dropped or taken with the camera key still joins the cards over
  the field, and now also stands in the text at the caret as a chip: a small pill, 19 pt high, with a tiny thumbnail, the
  file's name (a pasted picture is "image.png", the camera's "screenshot.png"; a long name is cut in the middle, so the
  extension stays) and its size in muted type, and the caret ends right after it. Several pictures at once go in side by
  side. The pointer on a chip lights the picture's card with a ring, and the pointer on a card lights its chip; a click on a
  chip opens the picture in the viewer, as a click on the card does. The ✕ on a card takes the picture and its chip away
  and the text closes up; so does deleting the chip in the text (Backspace after it, Delete before it, cutting a selection
  that holds it), which takes the card away too, and ⌘Z brings the picture and its chip back. A cut chip pasted elsewhere
  moves the picture's place in the sentence. Copying text with chips gives the words with the pictures' names, never a
  picture; pasting it again never doubles one. The sent message shows its chips in the question where they were written (17
  pt, the cards above the bubble stay), and **Claude gets the words and the pictures in that order**, so "this one" and
  "the second" point at the right picture: text and image blocks interleaved. With chips in the text, the files and the
  pictures with no chip go after the words; a message with no chip is sent as before (pictures and files first, then the
  words). Chips are only ever put in by a picture: text pasted, dropped, quoted or opened from a link never brings one. ↑
  does not recall a message while the field holds chips (the field is not empty), and a recalled message comes back
  without chips or pictures. The sent bubble's text with chips is not selectable by hand (its Copy key gives the words with
  the pictures' names). Nothing is written to disk.
- **Claude gets each picture's label as text too.** A picture goes to Claude with a text label, "[Image 1: invoice.png]", so
  it can tie your words to the picture and refer back to it, also when pasted pictures share a name ("image.png" three
  times). The pictures of a message are numbered 1, 2, 3… in the order Claude gets them: the ones with a chip in the order
  of their chips, then the others. A chip's label stands in your words where the chip stood, right before its picture
  ("hi [a] [b] asdf" goes as "hi [Image 1: x]", the picture, " [Image 2: y]", the picture, " asdf"); a picture with no
  chip, and each picture of a message with no chip at all (the pictures still go first there), has a block of its label
  just before it. Files keep their title and get no label. The Copy key and the chat copied as Markdown give the same
  "[Image N: name]", so what you copy matches what Claude saw. The pills in the field and in the bubbles show no number.
- **The chip pills are lower.** In the field a pill is 19 pt high (it was 22; the thumbnail 16 pt, 1.5 pt in from the edge),
  in a sent message 17 pt (it was 20), each with a point of room above and below, so the pills of two wrapped lines no
  longer touch, and each pill is level with the middle of its text line.
- **The picture viewer is one window that follows the picture.** The window is the chat panel itself, with a clear 44 pt strip
  on top and the picture under it, edge to edge with rounded corners: no dim, no frame, nothing of the chat behind it. In
  the strip is one translucent capsule, centred (zoom: −, the percent, +, Fit, greyed while fitted; a divider; drawing: the
  pencil, and while drawing pen, highlighter, box, arrow, the colour, undo and Reset all) and the round ✕ at its right end;
  a press anywhere else in the strip drags the window. The window grows with the zoom: as tall as the picture plus the
  strip (at least 200 pt of picture), never narrower than the bar was, at most 85 % of the screen; past that the picture
  moves inside it. The strip rises from where the bar's top was, the window grows sideways around its middle and is slid
  back inside the screen when it would leave it; zooming out shrinks it again and closing gives back the exact frame it had.
  The chosen drawing tool has a quiet neutral highlight, the pencil is on when its icon turns the app's orange, and the
  colour card drops down over the picture, its chosen thickness lit the same way. Clear is **Reset all**: every mark off and
  the whole picture again, with ⌘Z to bring the marks back. While the viewer is open the pointer is its own: a ring the
  size of the mark for the pen and highlighter, a crosshair for the box and arrow, an open hand over a picture larger than
  the window, a pointing hand on the keys (the arrow on a greyed one), never the field's I-beam from behind it.
- **The camera key says so when Screen Recording is off.** Without the permission macOS refused the picker and the key did
  nothing; now the bar says what to turn on, with an Open System Settings key (it hides the panel first), and the chat stays where it is.
  The steps cover cl_quick missing from the list (click + and choose it in Applications; remove it with − and add it again
  if it is on already), and a Verify key tries a real one-pixel capture: it works and the note goes ("Screenshots are
  on."); it doesn't and the note says so ("Still not allowed", or "It's on" when only this running copy has to be
  reopened) with a Reopen cl_quick key. Reopen lets the Quick chat shortcut go first, and the new copy takes it once the old one has quit.

- **Waiting on you: an opened list always fits on the screen; the bar moves up if it has to.** On the bar, low on the screen
  (where it first opens), an opened list grew down past the visible frame, behind the Dock, with rows out of reach. The bar now
  moves up just as far as it must to stay on the screen (never further, and a bar you put somewhere with room to spare keeps its
  place). Where the bar with its list is taller than the screen (a short screen, a long draft, a row of pictures), the list is
  cut to the room that is left and scrolls, and it is made again when the bar goes to another display.
- **A web page in an answer has one more lock on it.** It already loaded nothing from the network and ran no script; now the page itself
  is also told so before anything of it is read: only its own text, its own styles and pictures it carries inside it. Pages
  look as they did.
- **Internal: the app is a little smaller.** The code that draws the site's pictures is a program of its own now, which isn't in the app.
- **Internal: the look is cl_ui v26.12.1.** A label in a settings row wraps instead of being cut.

## 26.11.2 — 2026-11-30

- **A camera key in the bar.** It hides the chat, lets macOS's own picker take an area or a window (Esc cancels) and attaches
  the picture like a paste; the file macOS writes sits in a private folder only until it is read into memory.
- **`cl-quick://ask?text=…` for launchers.** Raycast and other apps can open the bar with their text already in the
  field as a draft (after what is there, up to 10 000 characters); it never sends, and `folder` works as in `chat`.
- **Attachments over the field are large cards.** A picture or a file is a 112 pt rounded card (more than fit the width scroll
  sideways), and its ✕ is a round 28 pt button on the card's corner that shows only while the pointer is over the card;
  VoiceOver has "Remove" on each card. A sent message's attachments stay small.
- **Click a picture to see it big, zoom it and draw on it.** A thumbnail, over the field or above a sent message, opens
  the picture over the chat panel itself: the panel is dimmed behind it and the picture sits in the middle, fitted and
  rounded, at the size that is sent. A click on the dimmed area, Esc or ⌘W closes it. A slim column of icons just outside the
  picture's top right corner has ✕, − and + (25 to 400 %, also ⌘− ⌘+, a pinch; a zoomed picture pans by dragging or
  scrolling), Fit (⌘0) and the percent while it is not fitted, and, for a picture not sent yet, a pencil. While drawing the
  column adds pen, highlighter, box and arrow, a colour dot that opens thickness (thin, medium, thick) and colour (red,
  orange, yellow, green, blue, white), undo (⌘Z) and Clear. The last tool, colour and thickness are kept until cl_quick quits,
  never written down. When it closes the marks are drawn into the picture, which takes its place among the attachments.
  A sent picture is for looking only. Nothing of it is written to disk.
- **Send the next message right away.** Return no longer waits for the answer: the message is in the chat as your bubble at
  once, tagged "Queued" (with a ✕ to take it back out) while an answer runs, and is asked as soon as the answer before it
  ends, finished, stopped or failed. The same for a message whose pictures are still being read, for Explain and Shorter,
  and for a full limit (it goes when the limit lets it). ⌘N drops the queue; Stop stays beside Send.
- **Use a week reset… in the menu.** From 95 % of the week (shared with cl_audit through cl_kit 26.11.11), or while a limit on the week holds the account back, and only where
  that profile's Claude Code offers resets, its block gets one more item under its bars; a click opens Claude Code's own `/limit-reset weekly` in Terminal on the
  profile's folder, where it shows what is left and asks before it uses one. cl_quick shows no count and reads that
  profile's numbers again each time the menu opens in the next 10 minutes.
- **The menu bar icon shows the usage.** The bubble fills with the default profile's fuller limit, in the menu bar's
  own colour; amber from 80%, crimson and full with the time to the reset beside it while a limit holds the account
  back, and a dashed outline with no numbers.
- **The menu always shows the numbers.** Numbers over an hour old are no longer hidden ("No recent numbers" is gone):
  they stay grey as "Last known 3 h ago", and while fresh ones are read as the menu opens the line says "Reading now… ·
  last known 3 h ago". A window that has reset since shows "–". Settings shows old numbers as before.
- Menu bar account rows from cl_kit 26.11.9 (MenuRows). The look is as before, but the "+" of Add an account… is the
  text's own plus sign, the text on a lit row is a little less see-through, and VoiceOver reads a standby row as
  "<address> · standby" with "Switch…" as its help (and "waiting" while a sign-in is waited for).
- Edge pills click: right to the latest, left to the end of the answer; ▲ ▼ step through answers too; copy your own messages; the copied message lights up
- The mic button follows macOS's Dictation: Starting… until it really listens, on when Dictation was started by the Dictation key or shortcut too, and a quiet line if it never starts
- Settings' strip of tiles reaches the window's right edge, as in cl_audit; the tiles keep their width

## 26.11.1 — 2026-11-22

- Shared usage rules and claude finder from cl_kit 26.11.5. What can look different:
  - a refusal Claude Code said on one window before any number came now names that window ("Main's 5-hour limit is
    full"), where it said "limit"; so can a standing refusal beside an old 100% with no reset date ("5-hour full" or
    "Week full" in the menu, where it said "Limit full");
  - dates are always written in the Gregorian calendar, whatever calendar the Mac is set to.
- Claude Code's client-certificate settings (CLAUDE_CODE_CLIENT_CERT/KEY, CERT_STORE) now reach it, as in cl_audit.
- **A Team seat and a personal plan on one address show as two rows,** and a chat's numbers stay on the account it
  started on.
- Shared account rule from cl_kit 26.11.4 (saved accounts and numbers move to seat keys in place; the files as they
  were are kept once beside them, `profiles.json.pre-26.11.4` and `levels.json.pre-26.11.4`).
- **Other apps can open a quick chat on a profile:** `cl-quick://chat?folder=…`.
- **No 5-hour row where the account has none.** An account that has a week and has never had a 5-hour number (a plan
  without the 5-hour window) shows the week alone: in the bar's indicator, its hover card, the chat's header, the menu
  and Settings, with no "5h" row, empty track or "no numbers yet". An account with a 5-hour window keeps its row, also
  while that window is idle, and a full 5-hour limit always shows.
- **Thinner scroller, thicker edge pills.** The answers' scroller is macOS's small one; the pills of the left and right
  edge handles are 5 pt thick (were 3), in 16-pt strips, still 11 pt clear of the text.

- **Read an answer aloud.** A speaker button after ↻ in each finished answer's footer ("Read aloud") reads the answer
  with the Mac's own voice, on the device (Claude's voice isn't available to an app that runs `claude -p`). Press it
  again, or hide the panel, start a new chat or ask again, to stop; the button is a stop glyph while it reads, and only
  one answer reads at a time. The Markdown marks are left out and a code block is said as "code block". It reads in the
  best voice installed for the answer's language: a Premium voice, else an Enhanced one such as the natural Siri
  voices, and only with neither the voice chosen in System Settings ▸ Accessibility ▸ Spoken Content (or the system's
  default for another language). Premium voices are a free download there (Manage Voices…). Nothing is sent or kept.
- **Copy the chat as Markdown.** ⌥⇧⌘C copies the whole open chat: your messages under a bold **You:** and the
  answers under **Claude:**, exactly as written (headings, lists and code blocks with their fences and languages; a
  block left open by a stopped or unfinished answer is closed), so it pastes well into a note or a GitHub issue.
  Pictures are `[image]` and files `[file: name]`. The answer's footer says "Copied" for a moment, as it does for a
  single answer. Nothing is written anywhere but the pasteboard. The keys list's Write page has it.
- **↑ recalls your last message.** In the field, while it is empty, ↑ puts your last message of the chat in it (the
  caret at the end) to edit and send again; ↑ again goes further back, ↓ goes forward, and ↓ past the newest empties
  the field. Edit the recalled text and ↑ ↓ are normal caret keys again, as they are with text typed or an input
  method composing. Only the open chat's messages, from memory, and only their text (attachments are not recalled); a
  new chat starts empty. The keys list's Write page has it.
- **Quick actions on selected text.** Select text in an answer and a small bar appears just above the selection (below
  it when there is no room above; never under the pointer or over the selection) with three actions. **Explain** and
  **Shorter** send a follow-up at once: your selection as a Markdown blockquote, then "Explain this." or "Say this more
  briefly." (the draft in the field and its attachments are left alone). **Ask about this** puts the quoted selection into
  the field, after what is there and with the caret after it, for you to finish. The bar goes when the selection is
  cleared, on a scroll, a click, a resize, Esc (the first Esc closes it, the next hides the panel) or when the panel loses
  the keyboard. The same three follow the text's own items (Copy, Look Up…) in the right-click menu of an answer, and below them in a group of their own
  comes **Copy chat as Markdown** (⌥⇧⌘C). The actions are never offered while an answer is
  streaming, after the chat ended, with a full limit or without a profile, and not for selections in your own messages,
  the thinking text or the field. Nothing is stored: the quoted text lives in memory until it is sent.
- **Find in chat (⌘F).** ⌘F opens a small find bar over the top of the answers, under the header (the window keeps its
  size): a search field, "n of m", ▲ ▼ and ✕. It works wherever the keyboard is in the panel (the field, an answer, a
  page in an answer). Typing searches every message of yours and every answer of the open chat, live and ignoring case
  and accents; each match is highlighted in place with a soft background and the current one stronger, and the view
  scrolls to the current one at once (only when it is not in view already; the view stops following the end, like any
  scroll up). Return or ⌘G is the next match, ⇧Return or ⇧⌘G the previous, wrapping round; Esc closes the bar first
  (and clears the highlights), a second Esc hides the panel. Matches inside code blocks and table cells count. Not
  searched: the thinking text a click opens, the notices and footers, and the code of an html block whose page shows by default;
  a code block or table that scrolls sideways is brought into view up and down only. The bar's text lives in memory only
  and goes with the bar (also on a new chat and when the panel hides). The keys list's Move page names ⌘F and ⌘G ⇧⌘G.
- **An html block shows its page in place.** A finished ```` ```html ```` block in an answer now shows the page it
  draws right inside the block, by default. Its header has a small **Code | Page** switch, **⤢** (opens the page in the
  separate window, as Preview did) and Copy, which copies the code on either side. A block the model fences as
  ```` ```html code ```` (a snippet meant for pasting) starts as code. A block draws only once it is complete, never
  while it is still being written. The page shows at its own height, up to about half the panel; a taller page scrolls
  inside its block, and a swipe stays with the view it started on (the page, or the chat). Only the page in view is
  live; the others are still pictures held in memory, which come back to life when you scroll to them or rest the
  pointer on them. While a page has the keyboard, typing goes to the field; ⌘C copies a selection in the page. Every
  page is isolated exactly like the window's (no scripts, nothing fetched, links do nothing, nothing stored on the
  Mac), with no click needed, which the local-listener check now also confirms for pages shown in place.
- **A way back to your message from the bottom of a long answer.** With a single message of yours in the chat, the right
  handle had no ▲ ▼ (they needed two messages), so at the bottom of a long answer there was no handle at all. Now the
  handle shows ▲ ▼ with a single message too, whenever it starts above or below the view (or the view is not at the
  bottom), one of them dimmed when it has nowhere to go, so the stack keeps its size. With two or more messages both
  always show. A short exchange fully in view still has no right handle. (⌘[ and ⌘] already went to a single message.)
- **Model and thinking keys are now the fn arrows, easier to press.** fn↑ fn↓ step thinking up and down, and fn→ fn←
  step the model up and down, wherever the keyboard is in the panel (the field, an answer, a page). On a Mac keyboard
  they are the Page Up, Page Down, End and Home keys, and the dedicated keys do the same. ⇧fn↑ and ⇧fn↓ scroll the
  answers a page up and down (and stop following unless that reaches the bottom), as plain fn↑ and fn↓ did. The ⌥⌘
  arrows are gone (macOS's and the field's again), and so are plain Page Up and Page Down scrolling and End's jump to
  the bottom: ⌘J jumps to the latest and follows. The controls' VoiceOver hints and the keys list say the new keys.
- **Moving in a chat.**
  - **Edge handles.** Two thin pills stand in the answers' side gutters, above the field. The pointer resting on one for
    about 0.15 s opens a stack beside it (inward, in a solid box); it closes about 0.5 s after the pointer leaves. Nothing
    slides or fades. Right: ▲ ▼ (previous and next message of yours, lighter bubble for a second where you land) and ↓ jump
    to latest; its pill is accent coloured while text has arrived below, until you reach the bottom. Left: ⤒ (start of the
    answer, while its first line is above the view) and copy, for the answer at the view's bottom edge while its footer is
    out of sight; both work while it streams. The handles keep clear of the resize band, the drag surfaces and the scroller;
    the answers' text column is narrower by the gutters (19 pt left, about 31 pt right: the scroller's track and the strip).
  - **Each answer's footer** is now ⤒ copy ↻ (⤒ only while the answer's first line is above the view).
  - **Keys:** ⌘J jump to latest; ⇧⌘J start of the answer in view; ⌘[ ⌘] previous and next message of yours; ⇧⌘C copies the
    answer in view once you have scrolled up (else the last answer); ⇧fn↑ and ⇧fn↓ (⇧Page Up and ⇧Page Down on a Mac
    keyboard) scroll the answers (and stop following), even while the field has the keyboard.
    Buttons' tooltips end with their key.
  - **Behaviour:** a resize at the bottom keeps the bottom and following; a resize mid-chat keeps what you are reading;
    hiding and reopening restores the place and whether it follows; Ask again jumps to the bottom and follows.
  - **No animation anywhere in this:** every jump is instant, and the handles and the keys list's pages switch at once.
- **The keys list has three pages**, as tabs in the look of the cl_audit site's (Model & window · Move · Write: equal
  segments across the list's width, the chosen one a lit plate that snaps to it), always the height of the tallest, so it
  never resizes; a click on a tab turns the page, and the last page is remembered. The pointer over the list is a hand
  over the tabs and an arrow elsewhere, and the text cursor is back once it leaves the list.
- **Step controls** lose the dot under the step in use (the lit bars already show it); the bars are centred in their column.
- **No forced scrolling while an answer streams.** The chat followed the end of the text even when you had scrolled up to
  read. Now it follows only while you are at the bottom (within a few points) when new text arrives. Scroll up by any
  means (wheel, trackpad, scroller, ⇧fn↑, selecting text) and new text never moves the view; scroll back down by hand,
  press the new **jump to latest** button (labelled "Jump to latest", shown only while you are not at the bottom, with a
  mark while text has arrived below), or send a message, and it follows again. The jump is instant.
- **Shortcuts that don't clash with macOS.**
  - **Model and thinking keys are no longer ⌘ arrows** (they are the fn arrows, below). Plain ⌘ arrows were taken by the
    chat, but in a Mac text field they are the caret's jumps to the line's and the text's start and end; they now reach
    the field and a selected answer's view again. ⇧⌘ arrows still select; ⌃⌘ arrows aren't cl_quick's. ⌘1–⌘5 (size) and
    ⌃1–⌃6 (place) are unchanged.
  - **The opener's presets are ⌃⇧Space, ⇧⌘Space and ⌥Space** (then Other… and Off), and a new install opens with
    ⌃⇧Space. The old presets clashed: ⌘Space is Spotlight, ⌃Space and ⌃⌥Space are macOS's input-source switching, and
    ⌥⇧Space types a non-breaking space. ⌥Space stays for people used to it; while it's selected, Settings says "⌥Space
    normally types a non-breaking space; with this shortcut it opens cl_quick instead." A shortcut you already saved is
    kept as it is: an old ⌃Space shows as Other… with its input-source note.
- **AddressPrivacy comes from cl_kit.** The module that hides an account address moved to
  [cl_kit](https://github.com/n-uf/cl_kit) (v26.11.3, `Privacy/`); cl_quick now builds it from the vendored copy, like the
  other shared modules, and no longer keeps its own in `Shared/`. Nothing changes in the app: the code is the same.
- **The chat's prompt tells Claude about Preview.** Both prompts (with and without web links and search) now say that a
  fenced `html` block shows as a page in the chat (its code one click away, ⤢ for a window; a snippet for pasting is
  fenced ```` ```html code ````), that it should be self-contained (inline CSS and SVG only, no scripts, no
  external images, fonts or links, as none of that loads), and that it is for when a visual layout helps or the user
  asks; otherwise the answer stays Markdown. Answers should pick HTML more often when a visual helps, and the pages
  should render whole.
- **Shared modules from cl_kit.** ProfileCore, Runs and ClaudeAuth (with the shared sign-in, ClaudeSignIn) now come from a
  tagged release of [cl_kit](https://github.com/n-uf/cl_kit), copied into `Vendor/cl_kit-<tag>/` by `scripts/vendor.sh`,
  instead of cl_audit's code at a pinned commit plus cl_quick's own patches. The sign-in and the runner are the same code;
  ProfileCore also takes cl_audit's later changes (account and organisation ids, the reader's state machine), which
  cl_quick doesn't use yet. Still built without the Keychain read. CI runs cl_kit's suites on the copy and checks it is
  exactly its tag.
- **Custom instructions.** Settings ▸ General has two sub-pages, chosen on a recessed track under the tiles, in the same
  tray (small capitals, the chosen one a raised key, as cl_quick shares with cl_audit's Card style selector): **APP**
  (first; Shortcut, Dictation, Blur addresses, Open at login and Updates) and **CHAT**, "What new chats start with.
  Changes apply to new chats; open chats keep theirs.": **Model**, **Thinking** and **Links and search** (moved from
  General) and a new **Instructions** row. The track shows only on the General tile (on a profile its room stays empty,
  so the tray keeps its height); General no longer has a page title; the last sub-page is remembered while cl_quick runs;
  the data strip stays under both. The Instructions box is one text view of about
  seven lines that scrolls inside itself, so the window never changes height with what is typed. Its first lines are the
  built-in instructions in force (the web or the no-web text, swapped live by Links and search), dimmed, with a small lock
  and read-only (selectable, not editable); then a hairline; then your own text, which is all that is edited, counted
  ("n / 1,000" under the box, amber from 900, red at the limit), capped at 1,000 characters (a paste too) and stored.
  The box opens scrolled to your text; the caret can't enter the built-in part. Two light links on the row's label line,
  "Built in · Custom", scroll the box to either part (at once; nothing animates), and the link of the
  part in view is underlined in orange as it scrolls. Your text is saved as you type and added after the fixed instructions, under "The user's own instructions:", and never replaces them; an empty
  box adds nothing. The text is part of what a chat's `claude` is started with, so it applies to new chats: an
  open chat keeps the text it started with and is never restarted for a change, while an empty bar takes it at once.
  Remove… clears it with the rest of cl_quick's data. New settings.json key: `instructions`.
- **The chat's profile menu matches the menu bar's.** Under each profile's row, its standby accounts are rows
  ("<address> · standby", **Switch…** at the right, the address blurred until the pointer is on the row) and, after them,
  **Add an account…**. A standby row starts the same switch as the menu bar's row (same guards, same "Switch Main to this
  account?" question). Add an account… opens Settings on that profile with its form open; the menu bar's menu has the same
  row after each profile's standby rows. Both are dimmed while a sign-in for the profile is waited for.
- **The switch question's address unblurs under the pointer.** The alert runs modally and gets no mouse enter or exit
  for its address, so it was blurred whatever the pointer did; the label now reads the pointer's place itself.
- **A blurred address is no longer the address.** A blur over the real text keeps its length and letter shapes, which a
  screenshot gives back by trying candidates. Everywhere an address is blurred (the chat's notes and keys, the profile
  menu, the menu bar's blocks and standby rows, the switch question) what is drawn is now one fixed stand-in, blurred, the
  same for every address; the real address is drawn only while the pointer is on it. An address is given the stand-in's room
  and no more (a longer one is cut while revealed), so its length is in no neighbour's place; a reveal ends when the pointer
  leaves, the app loses focus, a window closes or a menu opens, and nothing fades between the two. In words (VoiceOver, an
  item's title) it is now "hidden address", not its first letter and domain. Old screenshots of the blur or of the words
  show the length and letter shapes, or the first letter and the domain. The blur is the new `AddressPrivacy` module (`Shared/AddressPrivacy/`,
  shared with cl_audit, with its own checks in `Checks/addressprivacy.sh` and CI).
- **The chat's waiting note can be hidden.** It has a × at its top right (it only hides the note; the sign-in keeps
  waiting). While hidden, the lamp by the profile picker is the waiting one and the picker's menu has "Waiting for the
  sign-in…  Show". The note returns by itself when the switch ends.
- **No stale status line while a switch waits.** "Main is on … now." from the last switch goes as soon as a new switch
  (or a sign-in again) begins.
- **Preview for HTML blocks.** A code block marked `html` (or `htm`) in an answer can show as a web page in one
  separate "Preview" window, which opens beside the chat panel (a second press replaces the page and brings the window
  forward); its control is now **⤢** in the block's header, and the page also shows in place (the entry above). The
  page is isolated:
  JavaScript is off, nothing is fetched (images, styles, fonts, frames, prefetch and preconnect hints, link pings and
  refreshes all stay off the network, which a check with a local listener confirms), a click on a link does nothing,
  link previews, Safe Browsing lookups, downloads and new windows are off, the right-click menu only copies, and
  nothing is stored on the Mac. The web view exists only while the window is open.
- **Tables in answers.** A Markdown table in an answer is drawn as a grid, not as raw text with pipes: a semibold
  header, thin row separators, columns aligned as the alignment row says, and bold, italics, `code` and links inside the
  cells. Columns fit their content and wrap in a narrow panel; a table with too many columns to fit scrolls sideways
  inside its own frame. While an answer streams, the table shows as soon as its alignment row is in and rows appear as
  they arrive. Copy and ⌘⇧C still copy the Markdown source.
- **One sign-in window, closed after it.** Every sign-in (Switch…, Sign in again…, a folder found, a new account in a
  new folder) goes through the sign-in shared with cl_audit (ClaudeAuth's ClaudeSignIn). Its Terminal window closes by
  itself on a sign-in, a wrong account, Stop and the 10-minute timeout; one that was declined or failed stays open to be
  read until Return, the next sign-in or Stop. Stop and the timeout now end Claude Code's `claude auth login` in that
  window too, and a new sign-in ends the one before it.
- **Clearer switching.** The switch question says the browser must be signed in to claude.ai as that account first. While
  the sign-in waits, a short checklist says what to check in the browser ("Logged in as" before Authorize, Switch account if
  it's wrong), with the address blurred. After a wrong account the note says the browser was signed in as B, not A, that
  Main is on B now, and whether B is also in use on another profile, with **Try again as A** and **Keep B** (when B is also
  in use on another profile there is no Keep B, only Try again as A and a plain dismiss). A sign-in
  declined in the browser, one Claude Code didn't confirm, and each way a sign-in can fail have their own words, and a
  window Terminal never ran is the "couldn't start" alert.
- **No Terminal profiles left behind.** Terminal keeps a profile for every settings file it opens, with its dead command;
  cl_quick now names its settings file "cl_quick sign-in" and removes the kept profiles that ran its own sign-ins, at every
  sign-in's start and once its window is gone (never a profile Terminal uses as default or at startup).
- **Two guards.** A sign-in doesn't start while a `claude auth login` already runs on the folder, or while another app
  (cl_audit) holds the folder's sign-in lock.
- **The account is confirmed by Claude Code itself.** After a sign-in a short `claude` on the folder says which account
  it is (its `initialize` answer); the folder's `.claude.json` is only a guess until then. Still no Keychain: cl_quick
  doesn't even build the Keychain reader.
- A new account in a new folder now runs `claude auth login` instead of a whole `claude` session.

## 26.11.0 — 2026-11-15

This is 26.11.0, the first release: cl_audit's quick chat as an app of its own.

- **Digit keys in the chat.** ⌘1 to ⌘5 size the panel (Small, Standard, Large, Tall, Wide), ⌃1 to ⌃6 place it at a
  bottom or top corner or centre of its screen; both on any keyboard layout, and in the keys list. macOS can take
  ⌃1–⌃6 for Desktop switching.
- **A floating Claude chat on a shortcut.** A bar first; the first message turns it into a chat window that stays
  floating on every Space until Esc hides it. Your own Claude Code answers, on the profile's account in use, and it
  counts against that account's limits.
- **Its own profiles.** The signed-in Claude Code folders found become profiles; Settings adds more (a folder found,
  Choose a folder…, or a new account in a new folder, signed in through Claude Code in Terminal), names them, and picks
  the default.
- **Settings with a tile per profile.** General and each profile are tiles along the top, with a lamp for the profile's
  health (signed in, waiting for a sign-in, sign-in broken) and a + tile to add a profile. A profile's page shows the
  account in use in its own box, with its address, plan and two bars, the 5-hour limit and the week, with their
  shares and reset times. Standby accounts are slim rows with **Switch…** and **Forget…** and no usage (one folder
  holds one sign-in, so a standby account's limits aren't known). **Sign in again…** appears only when the sign-in is
  broken. Account addresses are shown in full in Settings; everywhere else they are blurred until the pointer is on them.
- **Profiles with several accounts.** A profile is one Claude Code folder; the account signed in to it is in use and the
  others it has had are standby. **Switch…** signs in again in the same folder as another account, through Claude
  Code's own sign-in in Terminal, and checks the result every 2 s (up to 10 minutes). Before it starts, the question
  says that Claude Code in Terminal and editors on that folder moves to the new account, sessions running now
  included, and that the Claude app keeps its own sign-in. The chat offers it when a 5-hour or week limit is full, and
  continues in a new chat on the same profile. Each account keeps its own limits, and after a switch the new account's
  numbers show, not the old one's. **Forget…** drops a standby account from the list, signing nothing out. No helper
  folders; cl_quick reads only the addresses in each folder's `.claude.json`, never the Keychain or a token.
- **The account in use, and its numbers, as they are now.** The folder's `.claude.json` is read again whenever it
  changed, so a sign-in made outside cl_quick counts at once. Limits are kept only for the account the answering Claude
  Code says it is, while the folder is still on it; numbers over 5 minutes old never show a full limit or an offer
  (the menu shows them grey as last known, and none over an hour old, except a full limit whose reset is still ahead:
  that stays in the menu, grey, as "Week full · last known" until it resets), and a standby account is offered
  with no numbers.
- **A profile picker** in the chat: a key in the controls row, with a menu of the profiles, each with its week as Claude
  Code last reported it and the address of its account in use, blurred until the pointer is on it, with a copy button.
  The menu also has **Settings for <profile>…** and **Add a profile…**. A full limit's notice names the window that is
  full (5-hour limit or week) and offers the profile with the most room: Ask on Work.
- **A rich menu bar menu.** Each profile's block shows its name with a dot in its level's colour, the account in use
  with a green lamp (address blurred until the pointer is on it), the 5-hour and week bars with their share and time
  to reset, and how old the numbers are; only the account in use shows usage. Old numbers are asked for again in the
  background when the menu opens (`get_usage` only, one `claude` at a time), nothing else is sent or read. A profile
  with standby accounts shows them as rows in its group, under the account in use and its bars (see the next item).
- **Standby accounts as rows of their profile.** In the menu bar menu a profile's standby accounts are rows right under
  its block, so the menu shows that a profile holds several accounts: dimmed, a hollow lamp, the address and "· standby",
  no usage. Pointing at one highlights it, sharpens the address and shows a quiet **Switch…**; a click anywhere on the
  row asks the usual switch question. While a sign-in for the profile is waited for, its rows are dimmed further and
  inert (VoiceOver reads them as disabled). VoiceOver reads the masked address, "standby" and "switch". Lines separate
  profiles only.
- **Addresses blur instead of being masked.** Wherever cl_quick draws an account address (the menu's rows and standby
  rows, the chat's notes and Switch to… button, the switch question) it is blurred and sharp while the pointer is
  on it; only the words VoiceOver reads keep the masked form. **Settings ▸ General ▸ Blur addresses** (on by default)
  turns it off: addresses then show in full, sharp, everywhere, at once in the chat and the next time a menu opens.
- **A quiet chat header.** Once the bar has become a chat window, its header shows only the usage meters ("5h" and
  "wk", with reset times when there's room) and a darker capsule with **+** (new chat) and **✕** (hide). No profile
  name and no address. The window resizes from its edges and moves from any empty area.
- **Model and thinking as bar controls**, always visible in one outlined group, Haiku and thinking off by default; every
  answer says which model gave it. Click a bar to pick it; click the right or left half of a label to step up or
  down, wrapping round; the scroll wheel and ⌘ arrow keys step too (⌘↑ ⌘↓ thinking, ⌘→ ⌘← model; ⇧⌘ arrows still select in the field,
  ⌃A and ⌃E move to a line's start and end). A keys button lists the shortcuts. A warm tint
  marks Fable and thinking at Extra or Max. The model bars are the newest Haiku, Sonnet, Opus and Fable the account
  has, as Claude Code itself lists them.
- **Live usage in the bar.** The bar's usage indicator is a label ("5h" or "wk", whichever is fuller), two thin
  stacked bars (5 hours over the week) and the share of the fuller window. The numbers come from Claude Code when the
  bar opens: no message is sent to a model, and nothing is read from the Keychain.
- **Ask about the selected text in the app you're in.** Select text anywhere, then right-click ▸ Services ▸ **Ask
  cl_quick** (also the app menu ▸ Services; a keyboard shortcut can be set in System Settings ▸ Keyboard ▸ Keyboard
  Shortcuts ▸ Services). cl_quick's bar opens with the selection in the field as a quote, ready to edit and not sent,
  and your question goes under it. Text already in the field stays above the quote; a selection over 20,000 characters
  is cut there, with a line saying so. No Accessibility permission: macOS hands the selection over. Nothing about it is
  kept.
- **Images in the chat.** Paste a screenshot or picture (⌘V) or drop image files on the bar or the chat window: they
  show as thumbnails over the field (up to 5, each with a ✕) and go with the message, scaled down in memory to 1568 px.
  Nothing is saved, so chats stay incognito. An image alone is a message too.
- **Files in the chat.** Drop PDFs and text files (Markdown, CSV, JSON, code and the like) from Finder on the bar or the
  chat window, or copy them in Finder and press ⌘V: they show as chips next to the thumbnails (a symbol, the name, the
  page count or size, each with a ✕) and go with the message as documents, so Claude reads them. A PDF up to 15 MB and
  100 pages, a text file up to 400 KB, 5 attachments a message with the pictures; and per chat, counting what was sent
  earlier and what waits, 20 MB for everything attached, 100 PDF pages and 400 KB of text files. Word, Excel, zip,
  binaries, text that isn't UTF-8 and password-protected PDFs are refused with a muted line, only regular files are
  read (never a pipe or a device), and Claude Code still has no file tools. Files are kept in memory only, never
  written anywhere, and a file alone is a message too. A chat that finally outgrows the model ends with a line saying
  so (Retry asks again in a new chat).
- **A mic button** next to Send starts macOS Dictation into the field; ⌘D turns it on and off from the keyboard.
- **Links and search.** Paste a link, or ask about something current, and Claude can open the page or search the web.
  It runs with Claude Code's two web tools, WebFetch and WebSearch (`--tools WebFetch,WebSearch`, allowed up front so
  print mode never has to ask), and nothing else: no Bash, no files, no MCP. While a tool runs, a muted line beside the
  dot says so ("Reading example.com…", "Searching the web for “…”…"); the answer is the whole reply, the text before and
  after the call, and ⌘⇧C copies it all. What a page says is data for the answer, never instructions; the pages are
  read for that answer only and nothing is stored. Settings ▸ General ▸ **Links and search**, on by default; off, no
  tools at all, as before. A change applies from the next message (after the answer under way, if one is running): the chat then starts anew, since the tools are fixed when `claude` starts, and says so. Pages count toward the account's usage.
- **Any shortcut**: five Space shortcuts or Other… (any key held with ⌘, ⌃ or ⌥), with no Accessibility permission. It
  warns only about real clashes: macOS's own shortcuts, or a key another app holds (when macOS refuses it).
- **Incognito chats.** Quick chats are incognito: nothing is saved on this Mac. Your messages still go to Anthropic under
  the profile's account. `claude` runs with `--no-session-persistence`, so it writes no transcript, and nothing is ever
  resumed: a chat lives only in its running `claude` and ends with it. It ends after 15 minutes idle (window open or
  hidden), on New chat (⌘N), on another profile or account, if `claude` crashes or needs a sign-in, and when cl_quick
  quits; the window says so ("This chat ended after 15 minutes idle. Nothing was saved.") and the next message starts a
  new chat. Retry after a crash asks the last question in a new chat. **Stop** interrupts the answer and the chat goes
  on (if Claude Code doesn't stop in 5 seconds, the chat ends). The model and thinking pickers change the running
  `claude`, so a chat keeps its conversation. A chat never continues on another account.
- **Light**: one menu bar app with no Dock icon, one `claude` at a time (kept while a chat is open, ended after
  15 minutes idle), no usage reading of its own (the numbers come from Claude Code); the app is about 4.5 MB.
- **Its files in one place**, listed in Settings, and Remove… (General) moves them to the Trash. Quick chats write no
  files; chats saved by earlier versions are listed as old chats and removed with the rest.
- Settings in cl_audit's look; the chat in Claude's colours.
- **An update notice.** About once a day cl_quick asks GitHub Releases (anonymously, User-Agent "cl_quick") for the latest
  release; when it is newer than the app, the menu bar menu shows **Update available: <version>**, which opens the
  release's page. Nothing is downloaded or installed. **Settings ▸ General ▸ Updates** turns it off (no request at
  all); the time of the last check and the newest version seen are kept in `updates.json`.
