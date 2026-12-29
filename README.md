# cl_quick

> [!CAUTION]
> ## Not yet stable
>
> **cl_quick is young and still changing. Its settings, the few files it stores and the way it talks to Claude Code are not final.**
>
> Version numbers are dates (YY.M.R), not semantic versions, so any release may change them, and a newer Claude Code can stop parts of cl_quick working until it is updated. cl_quick stores nothing beyond its settings and a few small files in `~/Library/Application Support/cl_quick` (levels.json, models.json, panel.json, profiles.json, settings.json and updates.json, plus a one-time copy of profiles.json and levels.json as they were before 26.11.4's seat keys, `*.pre-26.11.4`), its usage readings for cl_audit (`readings/v2/`, [below](#with-cl_audit)) and the work folders Claude Code runs in, and it has no backups or exports. Read the [CHANGELOG](CHANGELOG.md) before you upgrade.

A floating Claude chat for the Mac, on a shortcut. Press it over any app: a bar opens; the first message turns it into a
chat window that stays floating, on every Space, until Esc hides it. It never brings another app forward.

Your own Claude Code answers, on the profile's account in use, and it counts against that account's limits. cl_quick
is one menu bar app with no Dock icon and one `claude` at a time, kept while a chat is open and ended after 15 minutes
idle.

**Quick chats are incognito: nothing is saved on this Mac. Your messages still go to Anthropic under the profile's
account.** A chat lives only in the running `claude` (it runs with `--no-session-persistence`), so it ends with it: after
15 minutes idle, on New chat (⌘N), on another profile or account, if `claude` crashes, or when cl_quick quits. The
window then says "This chat ended after 15 minutes idle. Nothing was saved." and the next message starts a new chat.

## Install

Download `cl_quick.dmg` from the [latest release](https://github.com/n-uf/cl_quick/releases/latest), open the disk image
and drag cl_quick to Applications (or use `cl_quick.zip`, the same app), or build it from source (below). It needs an Apple silicon Mac,
macOS 13 or later and [Claude Code](https://code.claude.com/docs/en/setup), signed in. cl_quick isn't signed with an
Apple Developer ID yet, so the first time macOS says it can't verify the app: open System Settings ▸ Privacy &
Security and click **Open Anyway** (once). The release scripts can sign with a Developer ID and have Apple notarize
the download once a certificate and a notary profile exist: see [docs/signing.md](docs/signing.md).

To build it yourself: `./build.sh` (Xcode's command-line tools; it installs into /Applications and opens it), or
`./build.sh --no-install`. New UI goes in the `Modules/quick_ui/` module, not `Sources/`; `scripts/ui-guard.sh` fails the build
otherwise (see [CLAUDE.md](CLAUDE.md)).

## Profiles

A profile is a Claude Code folder cl_quick chats on: `~/.claude`, a `~/.claude-*` folder, or any folder set with
`CLAUDE_CONFIG_DIR`. On its first run cl_quick takes every one it finds that is signed in, named after the folder (Main
for `~/.claude`, Work for `~/.claude-work`); two folders signed in to the same account make one profile, `~/.claude`
first.

A profile has several accounts, one folder. A Claude Code folder holds one signed-in account at a time, so a profile
remembers the accounts that have been signed in to its folder: the one signed in now is **in use**, the others are
**standby**. Switching to a standby account means signing in again in the same folder as that account. There are no
helper folders: one profile, one folder.

In Settings (the menu bar icon ▸ Settings…) the profiles are tiles along the top, next to General and a **+** tile.
A tile has a lamp (green signed in, amber waiting for a sign-in, red when the sign-in is broken), the profile's name and
the account in use. A profile's page has:

- Its name and folder, and Show in Finder.
- **Enabled**. Off, cl_quick leaves the profile alone: it isn't in the menu bar's menu, the chat's picker or among the ways on from a
  full limit (Ask on …, Switch to …, ⇧⌘S), Waiting on you doesn't listen for it, and its usage isn't read. Nothing of it is lost: its
  folder, sign-in, sessions, standby accounts, API key and settings stay as they are, its tile and page stay here (dimmed, "Disabled"), and
  switching it on again brings all of it back. A chat on it moves to the first enabled profile, with what you typed; an answer on its way
  comes whole first. With every profile disabled the chat says "All profiles disabled" and points here. The choice is cl_quick's alone:
  cl_audit and Claude Code don't know of it, and Waiting on you's lines in Claude Code's settings stay (as when cl_quick isn't running).
- **Accounts**. The account in use comes first, in a box with its address, its plan, an "In use" tag and two bars, the
  5-hour limit and the week, each with its share and when it resets, as Claude Code last reported them (or "No limits
  yet"). Under it, each standby account is a row with its address and when it was last in use, and two buttons,
  **Switch…** and **Forget…**. A standby account shows no usage: one folder holds one sign-in, so its limits aren't
  known here. **Sign in again…** appears only when the sign-in is broken (or the folder has no account signed in).
  **Add an account…** asks for nothing: it opens Claude Code's sign-in in Terminal at once, and whichever account the
  browser is signed in to on claude.ai is the one added (a note says what to do in the browser; to add another account,
  switch accounts on claude.ai first). It then becomes the account in use and the earlier one goes to standby; if the
  browser signed in as the account already in use, the note says so and offers **Try again**. If another profile's sign-in is
  still waiting in the browser, the key asks first, because starting this one stops that one. Accounts are
  read from the folder's own `.claude.json`, never the Keychain.
- **API key**: a Console API key for this profile, so a chat can run on the API credit (the Ultra plan includes $200 a month
  for a linked Console organization) when the plan can't. Under Accounts, with no key it is one compact row ("API key", a short line and **Add key**, which
  opens the paste field in place);
  with one it shows its stand-in (`sk-ant-…` and the last 4 characters, never more), what is known of it ("Not checked yet",
  "Checked: works" once a chat has used it, "The key didn't work"), **Remove**, and **Use it**: *Never* (the key is kept; the
  chat's stop for a full limit gets one more small link, **Use the API key**, which moves that one chat onto it),
  *When the plan's limit is full* (the default: when no other profile and no standby account can take the chat, it goes on
  with the key instead of stopping, asks the same question again on it with the chat so far sent along, and says so once; it
  stays on the key until it ends. When Ask on … or Switch to … is offered, the usual stop shows it, with **Use the API key**
  beside it, and the chat is not moved by itself) and *Always* (every
  chat on the profile runs on the key from its first message). A chat on the key shows an "API key" tag in its header and
  "· API key" in the answer's footer. **Spent on this key through cl_quick** is this month's total of what the chats on
  it cost (cl_quick can only count its own chats, so the Console's figure can be higher); the menu bar shows it as one
  line, "API key · $12.40 this month", under the profile's usage. The key is kept in cl_quick's own Keychain entry (see
  below), is never shown again after Add, and is never written to a file.
- **In the chat**: Make default (the profile the shortcut opens on), whether the chat's profile picker offers it, and
  **Waiting on you**: one switch that, after a one-time Allow (nothing is added before it), lets cl_quick tell you in the
  chat which Claude Code sessions on this profile wait for you (a permission, a question, a finished turn), with Open on every
  row and Allow and Deny on a terminal session's permission (what it asks is shown whole before Allow; secrets are masked;
  a list of what each key does is in the CHANGELOG). A terminal session's question opens as a form in its row (the choices,
  or a typed answer) and goes to the session only when you press Send, as the answer Claude continues with; a Claude app
  session's question has Open and Copy question. Off removes what it added for the permission requests and questions.
- **Remove from cl_quick…**, which leaves the folder, its sign-in and its sessions as they are.

**Forget…** asks first, then drops a standby account from the profile's list. Nothing is signed out and no session is
touched; the account comes back if it signs in on that folder again.

Account addresses are shown in full in Settings. Everywhere else they are blurred until you click one, in the menus too (pointing at an address or highlighting its row with the
arrow keys shows nothing but a pointing hand where the menu allows it; a click on the blurred address shows it and the menu stays
open, and it blurs again when the pointer leaves it or the menu closes; a click on a readable address, or anywhere else on the
row, does what the row does); the words VoiceOver reads and an item's title say "hidden address" (nothing of the address: no first letter, length or domain). What is blurred is not the address: it is one fixed stand-in
(`abcdefghijkl@mnopqrst.com`), the same for every address, so a screenshot of the blur gives nothing back (a blur over the
real text keeps its length and letter shapes); the real address is drawn only after a click on it. This is the
`AddressPrivacy` module, shared with cl_audit in [cl_kit](https://github.com/n-uf/cl_kit) (`Privacy/`, README there).

The **+** tile adds a profile: a folder found on this Mac (Add, or Sign in… for one that isn't signed in), Choose a
folder… (it must be a signed-in Claude Code folder), or "A new account, in a new folder", which takes a name, makes
`~/.claude-<name>` and opens Claude Code's own sign-in for it in Terminal.

### Switching accounts

- cl_quick asks first: "Switch Main to this account?", with the account's address under it (blurred until you click
  it, while Blur addresses is on). The question says that Claude Code in Terminal and editors on
  that folder (for a folder other than `~/.claude`, Claude Code pointed at it with `CLAUDE_CONFIG_DIR`) moves to the new
  account, sessions running now included, and that the Claude app keeps its own sign-in. It's not just the quick chat.
  Its last line says the browser must be signed in to claude.ai as that account, and to switch it there first if it's on
  another one.
- Then Claude Code's own sign-in (`claude auth login --email …`) opens in Terminal and finishes in your browser. While it
  waits, a short checklist says what to do there: finish it in the browser; before pressing Authorize, check that "Logged
  in as" at the bottom of the page shows the address; if it doesn't, use Switch account there. In the chat the waiting
  note has a **×** at its top right that only hides it: the sign-in keeps waiting, the lamp by the profile picker is the
  amber waiting one meanwhile, and the picker's menu has a row "Waiting for the sign-in…  Show" that brings the note
  back (it also returns by itself when the switch ends). The line left by the last switch ("Main is on … now.") goes as
  soon as a new switch begins, so it never contradicts the waiting note. The
  browser's claude.ai session decides which account actually signs in, so cl_quick checks the result: it looks at the
  folder's `.claude.json` every 2 seconds, for at most 10 minutes, and once the login ends (or the file names another
  account) a short `claude` on the folder says which account it is. It never sees a password or a token and reads nothing
  from Claude Code's Keychain items. The sign-in is the one shared with cl_audit ([cl_kit](https://github.com/n-uf/cl_kit)'s ClaudeSignIn): one window at a time,
  closed after a sign-in, a wrong account, Stop or the timeout (Stop and the timeout end `claude auth login` too); one
  declined or failed stays open to be read until Return, the next sign-in or Stop.
- A switch that ends without the account wanted says what happened, in the chat and on the profile's page in Settings,
  each way in its own words. If another account signed in: "The browser was signed in as <b>, not
  <a>. Main is on <b> now." (and "<b> is also in use on Work." when it is; each address blurred), with two
  compact keys, **Try again as** the account wanted (the same switch again) and **Keep** the one it is on now; when that
  account is also in use on another profile there is no Keep, only Try again as and a plain Dismiss (OK in Settings). Declined in
  the browser: "The sign-in was declined in the browser. The account in use hasn't changed." Signed in but Claude Code
  didn't confirm which account: "Signed in, but Claude Code didn't confirm which account. Check the account line in the
  menu." (the folder may have changed, so it never says "hasn't changed"). After 10 minutes with no change it stops looking
  and says "No sign-in in 10 minutes." A login that failed, ended on nobody or lost its Terminal window has its own line
  too; a sign-in that couldn't start at all (the folder isn't there, one already open, Terminal didn't run it) is the
  "The sign-in couldn't start" alert. The others can be dismissed (Dismiss in the chat, OK in Settings).
- Limits belong to the account: after a switch the chat's new `claude` is asked for the new account's limits at once,
  and the new account's own numbers show, never the old account's. They are kept per account (its id in Claude Code's
  file), not per organization. The account in use is the folder's `.claude.json` as it is at that moment (read again
  whenever it changed), so a sign-in made outside cl_quick (`claude auth login`, /login, another app) counts at once.
  Numbers are kept only for the account the answering `claude` says it is (its `initialize` answer) and only while the
  folder is still on that account: an answer that arrives after the folder moved to another account is dropped.
- Addresses are in full in Settings' account rows, and blurred in its switch notes. Everywhere else they are blurred until you click one (the switch question's
  alert holds it under its words, in an accessory view); the words VoiceOver reads say "hidden address". In
  the chat's header there is none; the profile menu's rows have the address of the account in use, with a copy button
  beside it, and under each, in the same rows as the menu bar's menu, the profile's standby accounts (blurred until a click on
  the address), and the chat's notes about an account change blur it too. The switch question's address
  is clear after a click inside the alert as well. In a key ("Switch to <address>…", "Try again as <address>") a click on
  the address only shows it; a click beside it presses the key. A blurred address is the fixed stand-in blurred, never the address
  (`Checks/addressprivacy.sh` and the menu and panel suites assert it on what each piece draws); an address is given the
  stand-in's room and no more (a longer address is cut while revealed), so its length is never in a neighbour's place. A
  reveal ends at a second click, when the pointer leaves, the app loses focus, a window closes or a menu opens. **Settings ▸ General ▸ App ▸
  Blur addresses** (on by default) turns the blur off: addresses then show in full, sharp, and the words hold them in full.

## The menu bar menu

Besides Quick chat, Settings… and Quit, the menu bar icon's menu has a block for each profile, drawn as cl_audit's menu
draws it: the profile's name with a dot in the colour of its fuller limit, the account in use with a green lamp
(`<address> · in use`, the address blurred until you click it), two bars, **5-hour** and **Week**, in green,
amber and red by level, each with its share and the time to its reset ("13% in 1h 5m"). Right after a limit's name a
chip says whether you are ahead of pace ("ahead of pace" red, "on pace" grey, "room to spare" green, as in cl_audit), over a
thin bar that shows how much of the window has passed; a limit with no known reset time, or old numbers, has neither.
A muted line says when the numbers were read ("Updated 14:02 · 12 min ago"), with "Last refresh failed" when the last try
got no answer ("Claude Code had no new numbers" when it answered with none, "No answer from Claude Code" when it
didn't answer within 40 seconds). Numbers count as the account's state for 5 minutes (the chat acts only on those) and look as they are until
they are **old**, more than 15 minutes: then the header shows their age in amber ("43 min old", "14 h old", "1 d old"),
the bars are hatched with dimmed percentages (no pace bar or chip), and one amber line says "Numbers from 14:02 · the last
read failed", "· Claude Code had no new numbers", "· no answer from Claude Code" or "· reading now…" (with the day when it
isn't today). Old numbers never show a full limit as full now, except
one whose reset is still ahead ("Week full · 2 h 10 min old"), and a window that has reset since shows "–". Settings'
limit bars lose their colours at the same 15 minutes.
While cl_quick runs it keeps the numbers from getting old: about every 13 minutes (a timer looks every 15 seconds) it asks
Claude Code for the numbers of each signed-in profile whose numbers are 13 minutes old or more, or missing, one profile after
the other, so they stay under 15 minutes and turn amber only when reads fail. Numbers a chat answer or a menu read brought
count (no read then), and after a read that brought none the next one is 13 minutes after that try began, whatever the last
tries ended with. The first look is a minute after launch; nothing is read while the Mac sleeps, and after a wake it waits
30 seconds for the network and looks once (no catch-up reads). An open menu and the icon follow it as they follow a read the
menu started, and the menu keeps its height. There is no setting for it.
If cl_audit is on this Mac and read the same account more recently, cl_quick shows its numbers, with the time cl_audit read them,
and asks Claude Code nothing while they are recent enough ([With cl_audit](#with-cl_audit)). When Claude Code answers with no
numbers, the last ones stay with their age, and the line under them says so ("Claude Code had no new numbers").
As the menu opens, cl_quick asks Claude Code for fresh ones too (its `get_usage`; nothing goes to a model), and meanwhile
the amber line says "reading now…"; the answer replaces the numbers while the menu is open, and the menu keeps its height.
A menu open reads a profile at most every 3 minutes; after reads that brought no numbers (or no answer within 40 seconds) the wait
doubles, up to 15 minutes, and numbers bring it back to 3 (this wait is the menu's: it never holds back the 13-minute background read). The chat acts only on fresh ones (no full-limit notice, Ask on … or switch offer on numbers over 5 minutes old). A click on a block opens the quick chat on that profile. Only the account in use shows usage;
a profile with no numbers yet says "No usage yet" ("Reading now…" while they are asked for). A profile's standby accounts are rows in its group, under the
account in use and its bars: dimmed, with a hollow lamp, the address (blurred until the row is highlighted) and
"· standby", and no usage. Point at one and it is highlighted, the address turns sharp and a quiet **Switch…** shows at
the right; a click anywhere on the row asks the same question as Switch… in Settings. While a sign-in for the profile is
waited for, its standby rows are dimmed further and do nothing. Under the bars, before the standby rows, a profile whose
account in use is signed in and whose week shows 95% or more (last known numbers too), or that a limit on the week holds
back, has one more item, **Use a week reset…** (nothing under 95%, with no numbers, signed out or with a sign-in
problem; a full 5-hour limit alone doesn't count, as a weekly reset doesn't clear it; the threshold, the gate below and
the script are cl_kit's `WeekReset`, shared with cl_audit). A click
opens Terminal on that profile's folder with Claude Code's own `/limit-reset weekly` (the way Add an account… and Switch…
open Claude Code's sign-in: Terminal, the folder as `CLAUDE_CONFIG_DIR`; nothing is typed for you); Claude Code shows
what is left and asks before it uses one (if only a "full" reset is held, it says so, and `/limit-reset full` can be
typed there). cl_quick shows no count, claims nothing itself and never retries; each time the menu opens in the next 10
minutes it reads that profile's numbers again, whatever their age (the Yes may come minutes after the click), and that is
all it does afterwards. The item appears only where Claude Code offers resets: cl_quick looks in that profile's own
Claude Code config file (`.claude.json`, only for the reset feature's flag `tengu_cedar_ember` and its stamp, as Claude
Code last cached them) and shows nothing when the file is missing, unreadable, the cache is over 24 hours old, stamped
more than 5 minutes ahead of the clock, older than cl_quick's last sign-in on that folder (the earlier account's, until
Claude Code fetches again; remembered until cl_quick quits) or the feature isn't on. The older 5-hour reset's flag (`tengu_nifty_lemur`) never counts, and while it is on in the same cache
the item is hidden: its `/limit-reset` uses a reset without asking. After the standby rows (or straight after the block when
there are none) comes **Add an account…**: a plus and the words, in the same dimmed look; it opens Settings on that profile
with the sign-in already under way (no address to type), and is dimmed while a sign-in for the profile is waited for. Lines separate profiles
only, not a profile's block from its rows.

The chat's profile menu (the picker's) is built from the same rows: each profile's row (its week, its account in use with
the address blurred, a copy button) is followed by its standby accounts, each "<address> · standby" with **Switch…** at
the right on the highlight, and **Add an account…**. Choosing a standby account asks the same question and starts the same
switch as the menu bar's row (same guards: not while a sign-in is waited for on that profile, and only while the account
is still on standby); Add an account… hides the chat and opens Settings on that profile with the sign-in under way. After the
line come Settings for the chat's profile and Add a profile…, as before. The numbers are the ones Claude Code last gave cl_quick, shown at
once; when they are over 5 minutes old, opening the menu asks again in the background: one short-lived `claude` at a
time is sent `get_usage` and nothing else (no message to a model, no sign-in's token), at most once every 3
minutes for a profile.

The menu bar icon carries the usage too: the chat bubble fills from the bottom with the fuller limit (the 5-hour window
or the week, whichever is closer to full) of the account in use on the default profile (the first one if none is the
default), in the menu bar's own colour, so the amount reads from its height. It turns amber from 80%, and crimson and
full while a limit holds the account back, with the time to its reset beside it ("1h 42m"). With no numbers (none yet,
signed out, or every window reset since) it is a dashed outline. It shows the same numbers as the menu and reads nothing
of its own. When they are more than 15 minutes old (the menu's rule) an amber warning triangle takes the bubble's place,
with how old they are beside it ("43m", "3h", "2d"; VoiceOver says "43 min old").

## The chat

- Return sends, Shift-Return adds a line, Esc or ⌘W hides it, ⌘N starts a new chat.
- macOS underlines misspelled words in the field as you type (a right-click offers corrections); nothing is corrected by itself.
  Learn Spelling in that menu is macOS's own: it adds the word to your Mac's dictionary, only when you choose it.
- **Send at any time.** Return always takes the field at once, and the message is in the chat as your bubble. While an
  answer runs, it is queued: a small muted "Queued" under the bubble, with a ✕ that takes it back out (its text returns
  to the field when the field is empty). The queued messages are asked one by one, oldest first, each as soon as the answer
  before it has ended, whether it finished, you stopped it or it failed. The same holds for a message whose pictures or
  files are still being read (it goes when they are in and it is its turn), for Explain and Shorter on a selection, and for
  a full limit (the queue waits and goes when the limit lets it). The queue never goes on by itself after a failure the
  next message would meet again (Claude Code missing, not signed in), after a crash or a chat that got too long, or when
  the chat moved (another profile or account, a removed profile): the bubbles say "Held · send or Retry to go on", the
  failed answer stays on screen, and a Return (an empty field too) or Retry lets it go; typing or reopening the panel
  does not. ⌘N throws the queue away with the chat; hiding the panel keeps it. Stop stays beside Send while an answer
  runs. Find in chat and Copy chat as Markdown leave queued messages out. Nothing of it is written to disk.
- **Find in chat (⌘F).** ⌘F opens a find bar over the top of the answers, under the header (it never changes the window's
  size): a search field, "n of m", ▲ ▼ and ✕. It works wherever the keyboard is in the panel (the field, an answer, a page
  in an answer), once the chat has a message. Typing searches all of the open chat's messages and answers, live, ignoring
  case and accents; every match is highlighted in place (a soft background, the current one stronger) and the view scrolls
  to the current one at once, when it is not in view already (like any scroll up it stops following the end). Return or
  ⌘G is the next match, ⇧Return or ⇧⌘G the previous (wrapping round); the first Esc closes the bar and clears the
  highlights, the second hides the panel. Code blocks and table cells are searched too. Not searched: the thinking text,
  the notices and footers, and the code of an html block whose page shows by default; a block that scrolls sideways is
  brought into view up and down only. The bar's text is memory only: it goes with the bar (a new chat or hiding the
  panel close it), nothing about it is written to disk.
- **Quick actions on a selection.** Select text in an answer and a small bar appears just above it (below it when there is
  no room above; never under the pointer or over the selection): **Explain** and **Shorter** send a follow-up at once, the
  selection as a Markdown blockquote and then "Explain this." or "Say this more briefly." (the field's draft and any
  attachments stay as they are); **Ask about this** puts the quoted selection into the field, after what is there, the
  caret after it, for you to finish. The bar is a small window of its own, so it never takes the keyboard from the selection.
  It goes when the selection is cleared, on a scroll, a click, a resize, Esc (first Esc: the bar; then the panel) or when the
  panel loses the keyboard. The same three follow the text's own items in an answer's right-click menu, with **Copy chat as Markdown** (⌥⇧⌘C) in a
  group of its own below them. Only selections in an answer count (not your
  own messages, the thinking text or the field), and none is offered after the chat ended or without a
  profile (while an answer streams or a limit is full, Explain and Shorter are queued like a sent message). Nothing is written to disk.
- **Moving in a chat.** The chat follows the end of an answer as it streams only while you are at the bottom (within a few
  points) when new text arrives. Scroll up by any means (wheel, trackpad, scroller, ⇧fn↑, selecting text) and new text
  never moves the view; get back to the bottom (by hand, ⌘J or a click on the right pill) or send a message and it follows again.
  Resizing at the bottom keeps the bottom; resizing mid-chat keeps what you are reading in place; hiding and reopening the
  panel restores the place and whether it follows. Every jump is instant (nothing animates).
  - Two **edge handles** stand in the answers' side gutters, above the field: thin pills at rest. The pointer resting on one
    for about 0.15 s opens its stack beside it, inward over the text, in a solid box; it closes about 0.5 s after the pointer
    leaves both. The pills are buttons too (the pointer shows a tooltip; VoiceOver has the action by name). **Right:** a
    click on the pill jumps to the latest and follows again (⌘J; at the bottom it changes nothing; the pill takes the accent
    colour while text has arrived below, until you reach the bottom); its stack has ▲ ▼ (the previous and next message of
    yours, once there are two, or with one whenever the handle shows: it starts above or below the view, so a long answer
    read to the bottom still has a way back to its message; the landed bubble is lighter for about a second) and Copy for
    your message in view (its text; the bubble lights for a moment as it does when landed on; it shows only while such a
    message is on screen: the topmost one with at least 24 pt of it in the view). **Left:** a click on the pill goes to the
    end of the answer at the view's bottom edge, its footer row near the view's bottom (the last answer: the bottom, and it
    follows again); its stack has ▲ (the start of that answer when it is above the view's top, else the start of the answer
    before) ▼ (the next answer's start; both land the answer near the top, lit for a moment, and stop following) and Copy
    for the answer, while its footer is out of sight (also while it streams: copy takes the text so far; the answer lights
    for a moment). Each answer's own footer has ⤒ copy ↻ and a speaker (⤒ only while its first line is above the view).
  - **Keys** (the panel's own, exact modifiers; none is a text edit): ⌘J jump to latest, ⇧⌘J the start of the answer at the
    view's bottom edge (the last one at the bottom), ⌘[ and ⌘] the previous and next message of yours (nothing at the ends),
    ⌥⌘[ and ⌥⌘] the previous and next answer,
    ⇧⌘C copies the answer in view once you have scrolled up (else the last answer), and ⇧fn↑ and ⇧fn↓ (⇧Page Up and
    ⇧Page Down on a Mac keyboard: they scroll the answers a page, and stop following unless that reaches the bottom) work
    even while the field has the keyboard; plain arrows keep their text meaning there. ⌘J jumps to the latest and follows.
  - The handles keep clear of the window's resize band (under 4 pt deep), the drag surfaces and the answers' scroller: the left
    one stands 5 pt in, the right one inward of the scroller's track (17 pt), and the text column starts after them.
- Answers stream in as Markdown; tables (header, alignment row, rows) are drawn as a grid whose cells wrap to the
  panel's width and scroll sideways when there are too many columns; code blocks have Copy, and colours for Swift, TypeScript,
  JavaScript, Python, Rust, Go, shell, JSON, HTML, XML, CSS, SQL and diffs (any other, and one over 32 KB, is plain); under each answer Copy and a line like "answered by Haiku 5.5 ·
  2.4 s"; under the last one also Ask again.
  - **Preview: an `html` block shows its page in place.** Once its fence has closed (while it streams it is code), the
    block shows the page inside itself. Its top row has **Code | Page** (the side shown is marked; your click wins for that
    block), **⤢** (the page in its own window, as before) and Copy, which copies the code whichever side shows. ```` ```html ````
    shows the page first, ```` ```html code ```` the code first: Claude is told to fence a snippet meant for pasting into a
    file that way.
  - The page shows at its own height, up to about half the panel's; a taller one scrolls inside the block. A swipe stays
    with whatever it started over: once the page is at its end, the next swipe (or wheel turn) scrolls the chat, and a
    swipe that started over the chat goes on scrolling the chat as it passes over a page. A page that appears or grows
    above what you are reading doesn't move it.
  - A click in the page lets you select its text and copy it with ⌘C; typing goes on to the reply field, and a click that
    selects nothing gives the keyboard back to the field.
  - Only the page in view is live: the others show a still picture of themselves (kept in memory only, gone with the chat)
    until they come back into view or the pointer rests on them, so nothing runs out of sight.
  - In the chat and in the window alike the page is isolated: no scripts, nothing fetched from the network, links, forms
    and downloads do nothing, and nothing about it is stored on the Mac. When that can't be set up, the block shows its code
    and says so.
- The header (once the bar has become a chat window) shows only the usage meters, "5h" and "wk", each with its bar,
  its share and, when there's room, when it resets, and, at the right, a darker capsule with **+** (new chat) and **✕**
  (hide). No profile name and no address. The empty part of the header moves the window.
- Under the field, in one row: the profile, then the model (Haiku by default) and thinking (off by default) together in
  one outlined group, always visible, then a keys button, and at the end the mic and Send. A pick holds for that chat;
  a new chat goes back to the defaults.
  - Model and thinking are rows of bars. Click a bar to pick it. Click the right half of a control's label for the next
    value up and the left half for the one before, wrapping round past either end. The scroll wheel steps too, and so
    do fn↑ and fn↓ (thinking) and fn→ and fn← (model), wherever the keyboard is in the panel. On a Mac keyboard these are
    the Page Up, Page Down, End and Home keys, and the dedicated keys do the same; with ⌘, ⌥ or ⌃ they are not
    cl_quick's, and nor are ⇧End and ⇧Home (⇧fn↑ and ⇧fn↓ scroll the answers). Plain ⌘ and ⌥⌘ arrows are macOS's own and
    reach the field (the caret jumps to the line's or the text's start and end) and a selected answer's view; ⇧⌘ arrows
    still select, and ⌃⌘ arrows aren't cl_quick's.
  - A warm tint marks the costly steps: Fable, and thinking at Extra or Max.
  - A model whose thinking can't be turned off (Claude Code says which) has no **Off** step: its bar keeps its place in
    the row, faint and inert, and a saved Off runs as the lowest effort the model takes.
  - The model bars are the newest Haiku, Sonnet, Opus and Fable the account has, as Claude Code itself lists them.
  - **Digit keys** work while the panel has the keyboard, in the bar and in the chat window:
    - **⌘1 to ⌘5 size the panel,** as if you had sized it by hand: Small 420 × 440, Standard 520 × 580 (the first
      size), Large 720 × 760, Tall (the width it has, the screen's full visible height), Wide 960 × 70% of the
      screen's height. In the bar only the width changes (its height follows its content); in the chat window both
      do, and the chat keeps that size afterwards. The panel stays where it is: the corner or edge centre of its
      nearest place (as ⌃1–⌃6 name them) holds still, and a size larger than the screen is cut to it.
    - **⌃1 to ⌃6 place the panel on its screen,** at the size it has: ⌃1, ⌃2, ⌃3 bottom left, centre, right; ⌃4, ⌃5,
      ⌃6 top left, centre, right. The place is within the screen's visible frame (the menu bar and the Dock stay clear;
      the bottom keeps the 85 pt gap the first opening has, so ⌃2 is that place). The bar keeps growing as it does
      wherever you drag it. macOS can take ⌃1–⌃6 for itself: when "Switch to Desktop N" is turned on in System
      Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Mission Control, cl_quick never sees those keys.
  - The keys button opens a list of the shortcuts on three pages, under tabs in the look of the cl_audit site's (Model &
    window · Move · Write; click a tab to turn the page; the last page is remembered while cl_quick runs). The pointer is a
    hand over the tabs and an arrow elsewhere on the list, and the text cursor is back once it leaves the list:
    - **Model & window:** fn↑ fn↓ (thinking), fn→ fn← (model), the label halves, ⌘1–⌘5 (size), ⌃1–⌃6 (place) and ⇧⌘S
      (a full limit's first free way on).
    - **Move:** ⌘J (latest, and follow), ⇧⌘J, ⌘[ ⌘], ⌥⌘[ ⌥⌘] and ⇧fn↑ ⇧fn↓ (scroll the answers) (see "Moving in a chat" above), ⌘F
      (find in chat) and ⌘G ⇧⌘G (next, previous match).
    - **Write:** Return, ⇧Return, ⌘N, ⌘D (Dictation on/off), ⇧⌘C (copy the answer in view), Esc and ⌘W, the shortcut
      that opens cl_quick, ↑ in an empty field (your earlier messages) and ⌥⇧⌘C (copy the chat as Markdown).

    The list is as tall on every page, so switching never resizes it. A click elsewhere or Esc closes it.
  - In the bar (before the first message) the row also has the usage indicator: a label ("5h" or "wk", whichever is
    fuller), two thin stacked bars (the 5-hour window over the week) and the share of the fuller window, such as
    "5h ▬ 78%" ("full" when a limit is full). On a narrow bar it drops the share, then the label.
- The profile is a key in that row (a dot in the colour of its fuller limit, and its name). It opens a menu with each
  profile, its week under the name, and its account in use's address, blurred until you click it, with a copy
  button beside it (the copy shows "Copied" for a moment); below, **Settings for <profile>…** and **Add a profile…**.
  The address is nowhere else in the chat.
- Voice input (trial): on macOS 26 and later the mic button first tries Apple's on-device speech-to-text (SpeechTranscriber) for
  the language of your keyboard, with its words shown at the caret as you speak; where that isn't possible (an older macOS, a
  language it doesn't support, its language assets not installed yet, no microphone permission) it uses macOS Dictation as
  below, and the mic then carries a tiny muted dot. Nothing is recorded or kept. Settings ▸ General ▸ Speech ▸ **Voice input**
  chooses: **Automatic** (the default), **On this Mac** (sets the language up first if it isn't yet) or **macOS Dictation**;
  where "On this Mac" can't run (macOS before 26, a language it doesn't support) the row says so and macOS Dictation is used.
- The mic button left of Send starts macOS Dictation into the field (cl_quick stays in the background: the panel takes
  the keyboard as it does for the shortcut, so Dictation types into the field, not the app behind); ⌘D does the same
  as a click, on and off (also for a Dictation macOS's own shortcut started); a click again,
  sending, a new chat or hiding stops it. With Dictation off in macOS it says once where to turn it on. Return while
  dictating stops it and shows the text, and Return again sends it (Settings ▸ General ▸ Speech ▸ **Dictation** can make the
  first Return send at once). The field grows with what you dictate.
- **⇧⌘C** copies the answer in view once you have scrolled up, else the latest complete answer, the same as that
  answer's Copy button.
- **↑ recalls your last message.** In the field, while it is empty (and nothing is being composed), ↑ puts your last
  message of this chat in it, the caret at the end, to edit and send again; ↑ again goes further back, ↓ goes forward, and
  ↓ past the newest leaves the field empty. Once you edit the recalled text, ↑ and ↓ are the caret's again. Only this
  chat's messages are recalled, from memory (a new chat starts empty), and only their text: attachments are not brought
  back. A repeat of the message before is skipped. While a recalled message is unedited, ↑ (and ⌃P) goes to the older
  message even when this one has several lines, and ↓ (⌃N) to the newer; to move the caret inside it, edit it first or
  use ←.
- **Copy the chat as Markdown.** **⌥⇧⌘C** copies the
  whole open chat: each message of yours under a bold **You:** and each answer under **Claude:**, as the answer was
  written (its headings, lists and code blocks with their fences and languages stay), a blank line between all of
  them, so it pastes well into a note or a GitHub issue. A picture is `[image]` and a file `[file: name]` after the
  message's text. A message with no answer (it failed) has no Claude part; an answer still streaming has its text so
  far. The answer's footer says "Copied" for a moment, as for a single answer. Nothing is kept: the copy is made from
  the chat in memory and goes only to the pasteboard. On a layout whose letters aren't Latin (Cyrillic) ⌥⇧⌘C follows
  the C key's place.
- **Read aloud.** The speaker button at the end of a finished answer's footer (after ↻; tooltip "Read aloud") reads the
  answer with the Mac's own voice, on the device: the text never leaves the Mac, and nothing is kept. (Claude's own
  voice is not available to an app that runs `claude -p`, so this is macOS's speech.) The button turns into a stop
  glyph ("Stop reading") while it reads; press it again to stop. Only one answer reads at a time: pressing another
  answer's speaker moves the reading there. Esc or hiding the panel, a new chat, and an answer that starts again also
  stop it. What is read is the answer's plain text: the Markdown marks (bold, links, headings, list marks, table
  pipes) are left out, and a code block is not read out: you hear "code block" in its place. The answer is read in the
  best voice installed for its language (your Mac's own when it can't be told): a Premium voice first, then an
  Enhanced one (the natural Siri voices are among them); between voices of the same quality, the one chosen in Spoken
  Content, then your region's accent. With only the
  compact voices installed, an answer in your own language is read in the voice chosen in System Settings ▸
  Accessibility ▸ Spoken Content and one in another language in the system's default voice for it (yours when none is
  installed). Better voices are a free download there: System voice ▸ Manage Voices…, then a Premium voice such as Ava
  or Zoe. Novelty voices and a Personal Voice are never used. It has no key.
- **Ask about the selected text in any app.** Select text, then right-click ▸ Services ▸ **Ask cl_quick** (also the
  app menu ▸ Services; a keyboard shortcut can be set in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services).
  The bar opens with the selection in the field as a quote, ready to edit and not sent, and your question goes under
  it. Text already in the field stays above the quote; a selection over 20,000 characters is cut there, with a line
  saying so. No Accessibility permission: macOS hands the selection over. Nothing about it is kept.
- **Keyboard layouts.** The chat's shortcuts and paste (⌘V, ⌘C, ⌘X, ⌘A, ⌘Z, ⌘N, ⌘W, ⌘D, ⇧⌘C) work on Cyrillic
  layouts such as Russian and Ukrainian too: on a layout whose letters aren't Latin they follow the key's place. The
  digit keys (⌘ with 1 to 5, ⌃ with 1 to 6) follow the key too, on the number row and the keypad, on any layout.
- **Images.** ⌘V with a screenshot or picture on the clipboard (⌃⇧⌘4 copies one), or with image files copied in Finder,
  attaches it; so does dropping image files or a picture from a page on the bar or the chat window. Each shows as a
  large card over the field (a ✕ shows on its corner while the pointer is over it; Delete in an empty field removes the last one); up to 5 go with a message,
  and a sixth is left out with a line saying so. Text on the clipboard always pastes as text. An image alone is a
  message too. A picture also stands in the text at the caret as a chip (a tiny thumbnail, its name and size): the
  pointer on a chip lights its card and the other way round, a click opens it, and deleting the chip or the card removes
  both; Claude receives the words and the pictures in the order the chips stand. Each is scaled down in memory to 1568 px on its long side and sent as PNG (JPEG for a large photo) in
  the same connection as the text, so it stays incognito: no file is made for it, and the chat shows it only as a
  thumbnail until it ends. A file you drop is read, never copied; a picture file over 256 MB is refused unread.
  The camera key in the bar takes a screenshot: the chat steps aside, macOS's own picker comes up (drag an area, Space
  for a window, Esc to cancel, which attaches nothing) and the picture attaches like a paste. It needs Screen Recording
  (cl_quick, in System Settings ▸ Privacy & Security ▸ Screen & System Audio Recording): the first press without it asks macOS
  once per run (macOS lists only apps that asked, so cl_quick may not be in the list: the note says to click + below
  the list and choose cl_quick in Applications, and to remove it with − and add it again with + if it is on already:
  an update without a Developer ID signature can need that), and the bar says "Screenshots
  need Screen Recording permission" with an Open System Settings key (a note of its own, beside any other notice; no
  picker comes up; the key hides the panel so it never covers the switch, and the note is still there when the panel
  comes back) and a Verify key. Verify tries a real one-pixel, silent capture (`screencapture -x -R0,0,1,1` into the same
  private folder, deleted at once, no window, no relaunch) and checks that macOS now allows it: it works, and the note
  goes with a short "Screenshots are on." (the next press captures; the key reads "Checking…" and is off meanwhile). If
  the capture failed, the note says "Still not allowed"; if it worked but macOS still answers no to this running copy,
  "It's on. Reopen cl_quick to use it." (macOS 15 and later only: on 13 and 14 a refused capture still draws the
  wallpaper and can't be told from a grant, so there it says "Still not allowed"; a capture that hangs is ended after
  5 s and counts as refused). Both come with a Reopen cl_quick key ("this chat closes" when a chat, a draft or queued messages would be lost):
  it lets the Quick chat shortcut go, starts a new copy of the app and quits this one the way a quit does; the new copy waits
  until the old one has gone before taking the shortcut and sweeping its private folders. If the new copy can't start, the
  note says to quit and open cl_quick again. Until cl_quick has a Developer ID signature the
  permission may have to be granted again after an update. `screencapture` writes a file or the clipboard, and cl_quick
  never uses the clipboard: it writes into a private folder of its own, the picture is read into memory and the file
  deleted at once (a crash's leftover goes at the next launch, and quitting cl_quick ends a picker still up and clears
  the folder). Holding ⌃ while picking sends the picture to the clipboard instead, as macOS does; then nothing is
  attached.
- **Files.** The same two ways take a PDF or a text file: drop files from Finder on the bar or the chat window, or copy
  them in Finder and press ⌘V. A PDF (up to 15 MB and 100 pages) and any text or code file (txt, Markdown, CSV, JSON,
  YAML, XML, HTML, logs, Swift, Python, JavaScript/TypeScript, Go, Rust, Java, C, Ruby, shell, SQL, TOML, CSS and the
  like; up to 400 KB, UTF-8) show as cards next to the pictures: a symbol, the name and the page count or size, each
  with the same ✕ on hover. They count toward the 5 attachments of a message with the pictures. The whole conversation goes to the
  model with every message, so a chat also holds at most about 20 MB of attachments, 100 PDF pages and 400 KB of text
  files in all, counting what was sent earlier in it and what waits in the field (✕ gives the room back, a new chat
  starts from nothing); past that a muted line says so. Claude reads what you attached, with that message; it gets no
  access to your files or folders, and only regular files are read (a link to one is followed; pipes and devices are
  refused). A file it can't read (Word, Excel, zip, binaries, text that isn't UTF-8, a password-protected PDF) is
  refused with a muted line over the field ("cl_quick can't read .docx files yet."); one over a limit says by how much
  ("too long: 140 pages, up to 100"). A file alone is a message too, and the chat shows the chips, never the content.
  If a long chat finally outgrows the model ("Prompt is too long"), the chat ends with a line saying so; Retry asks the
  question again in a new one.
- **Links and search** (off by default; Settings ▸ General ▸ Chat turns it on). Paste a link in a message, or ask about
  something current, and Claude can read the page or search the web. While it does, a muted line beside the dot says what
  it is doing ("Reading example.com…", "Searching the web for “…”…") and goes when the text resumes; the answer is the
  whole reply (the text before and after the call), and Copy and ⌘⇧C take all of it. Stop works while a page is being
  read. Pages count toward the account's usage, like any answer. A change of the setting applies from the next message
  (after the answer under way, if one is running); the tools are fixed when `claude` starts, so that message starts a new
  chat and the window says "New chat; nothing from the last one was carried over."
  With the setting on, a chat still loses both tools once local context enters it: an attached file, a picture or
  screenshot, or several lines of text that you paste or drop, or that a `cl-quick://ask` link or the Services entry puts in
  the field. (One line, also with a line break at its end, is not that.) Nothing gives them back in that chat, not even
  taking the attachment out again. The chat itself goes on: its earlier messages go along to a `claude` without the
  tools. A new chat (⌘N) has the tools again; a draft, a queued message or a message brought back with ↑ keeps its mark
  when it moves to a new chat, another profile or another account.
- The window resizes from its edges and corners, and moves from any empty area of it (the header, the gaps around
  and between answers); the field, the buttons and the controls never move it.
- The limits show in cl_audit's colours: green, amber from 50%, red from 80%, crimson from 95%. The numbers come from
  the chat's own Claude Code: it starts as the bar opens (the same `claude` the chat then uses; with nothing asked it
  ends after 3 minutes) and is asked for the account's limits then, after each answer, and when the bar opens again (at
  most once a minute) (Claude Code's `get_usage`, which sends no message to a model and uses its own sign-in, and reads
  nothing from the Keychain). After each answer Claude Code also reports them on its own, which stays as the fallback.
- When a profile's 5-hour limit or week is full, the chat's notice names the window that is full ("Main's 5-hour limit
  is full, resets 23:20.") and offers the profile with the most room: **Ask on Work** sends your question there. If the
  profile has a standby account, it also offers the one seen most recently, with no numbers (a standby account shows no
  usage: "<address> is on standby."), as
  **Switch to <address>…** (the address blurred): after the sign-in the chat starts a new chat on the same profile (a chat may not
  carry across accounts) and sends what you had typed, with a line saying "Main is on <address> now." **⇧⌘S** presses the first
  of the two (it shows the key; Switch to … still asks first); with none offered, or while a switch is under way, it does nothing.
- If a profile's Claude Code isn't signed in, the notice offers **Sign in…** (Claude Code's own sign-in, in Terminal)
  and Try again, which asks the question in a new chat.
- **Stop** ends the answer where it is and the chat goes on (an interrupt to the same `claude`, which still remembers
  the conversation). If Claude Code doesn't stop in 5 seconds, the chat ends instead.
- If Claude Code stops mid-answer, the window keeps what arrived and says the chat ended; Retry asks the last question
  in a new chat. The model and thinking pickers change the running `claude`, so a chat keeps its conversation.

## Settings ▸ General

Three sub-pages, chosen on a recessed track of small capitals under the tiles (in the same tray; shown only on the General
tile): **APP** (first; the last one shown is remembered), **CHAT** and **SPEECH**, then, under all three, a strip for cl_quick's own data.

**APP:**

- **Shortcut**: ⌃⇧Space by default, with ⇧⌘Space and ⌥Space, Other… for any key with ⌘, ⌃ or ⌥, or Off. ⌥Space stays for
  those used to it: it normally types a non-breaking space, and a line says so while it's selected. A shortcut saved by
  an earlier version is kept as it is, even if it's no longer one of these (⌃Space shows as Other…, with its note). It warns
  only about real clashes, and with a way out (a button that picks a preset none of macOS's own shortcuts uses):
  - a macOS shortcut that uses the key, as this Mac has them set (Spotlight, Finder's search, the input sources);
  - a key another app holds, when macOS refuses to register it ("taken by another app").

  Other apps' shortcuts can't be read, and macOS lets two apps register the same key, so nothing else is guessed at: if
  the key also opens something else, pick another. It's registered the way macOS's own app shortcuts are, so there's no
  Accessibility permission to give.
- **Blur addresses**, **Open at login** (in the menu bar, ready for the shortcut) and **Updates**: on by default. About
  once a day cl_quick checks GitHub Releases and, when a newer version exists, the
  menu bar menu shows **Update available: 26.11.3**; it opens the release's page in your browser. Nothing is
  downloaded or installed by the app. Off: no request at all (see "What it keeps, and what it sends").
- **Diagnostics…**: what cl_quick finds out about itself on this Mac, each with whether it is fine: its version, folder and shortcut;
  Claude Code and its version (`claude --version`, the one program it starts); your profiles, their folders, sign-ins and how old their
  numbers are; the readings shared with cl_audit; Waiting on you's helper; and voice input. It only reads: it writes no file of its
  own, sends nothing and never opens the Keychain or a sign-in. **Copy Report** and **Save Report…** give the same as a text you can send to someone:
  without addresses, account ids, keys, your folders, your name or your profiles' names, and never a word of a chat.

**CHAT**, "What new chats start with. Changes apply to new chats; open chats keep theirs.":

- **Model** and **Thinking** for a new chat. The model is one of four families, Haiku, Sonnet, Opus and Fable, each the
  newest the account has, by Claude Code's own list (asked when a chat's `claude` starts, with `initialize`, which sends
  nothing to a model; kept per profile and account in models.json). A family the account lacks isn't offered. Thinking
  is Off or the efforts the chosen model takes (Low, Medium, High, Extra, Max); a step it doesn't take moves to the
  nearest. For a model whose thinking can't be turned off, Settings lists only the efforts it takes; a saved Off stays
  saved, for the models that take it. Before any list is known: the four aliases, and Low to High. The setting
  keeps the family, not a version.
- **Links and search**: off by default (a settings file that already says `"webLinks": true` stays on until you turn it off).
  "Claude can open links and search the web. Pages count toward your usage." Off: Claude runs with no tools, and a link in a
  message is only text. A change applies from the next message, in a new chat. On, a chat still loses the tools for good once
  a file, a picture or several pasted lines enter it, and goes on without them.
- **Instructions**: a few lines of your own ("Answer in Ukrainian unless I write in another language."), at most
  1,000 characters (typing and pasting stop there; a counter under the box, "n / 1,000", turns amber from 900 and red at
  the limit). The box is one text view of about seven lines that scrolls inside itself: the window never changes height
  with what is typed. Its first lines are the built-in instructions in force, dimmed and read-only (a small lock; the web
  or the no-web text, by Links and search, swapped live), then a hairline, then your text; it opens scrolled to your text.
  Two light links on the label line, "Built in · Custom", scroll the box to either part (at once; nothing
  animates); the one in view is underlined in orange. Only your part is edited, counted, capped and stored; the
  caret can't enter the built-in part, and selecting and copying it is fine. Saved as you type, for the app (not per profile). Your text is
  added **after** cl_quick's fixed instructions, under "The user's own instructions:", and never replaces them (with
  Links and search on, the fixed text is what says that a page's text is data, not instructions); an empty box adds
  nothing. They apply to new chats: the
  instructions are part of what a chat's `claude` is started with, so an open chat keeps the text it started with and is
  never restarted for a change (an empty bar takes it at once). Remove… clears them with the rest.

**SPEECH**, "How you talk to the chat.":

- **Dictation**: what Return does after dictating. **Shows text first** (the default: "Return after dictation shows
  the text; Return again sends it.") or **Sends at once** ("Return after dictation sends the text at once.").
- **Hold to talk**: one switch, off until chosen.
- **Voice input**: what the mic button uses. **Automatic** (the default): your words become text on this Mac when it can
  (macOS 26 or later, a language it supports, its language set up), otherwise macOS Dictation does it. **On this Mac**:
  always on this Mac, setting the language up first when it isn't yet (the button waits for it). **macOS Dictation**:
  as before. Where "On this Mac" can't run (macOS before 26, a language it doesn't support, the microphone not allowed) the
  row still offers it and, only then, says in one quiet line under the choices, for example "Not available for Russian on
  this Mac. Using macOS Dictation.", and Dictation is used (with nothing to say the row is just the choices, so the page keeps
  its height; each choice's tooltip says what it does). A change applies to the next press of the mic. The choice is kept with the other
  settings, and nothing is recorded or kept of what you say.

**The strip at the bottom**: with the incognito note ("Quick chats are incognito: nothing is saved on this Mac."), the size of
cl_quick's own files, any old chats saved by earlier versions, **Show in Finder**, and **Remove…**, which moves
cl_quick's data to the Trash.

## What it keeps, and what it sends

- `~/Library/Application Support/cl_quick/`: its profiles (with the addresses and ids of their accounts, never tokens),
  settings, the limits last reported per account, where you put the chat's panel on each display (`panel.json`: the display's
  own id and resolution, a place and a size), and the work folders Claude Code runs in. Outside it: the login item,
  and any folder "A new account, in a new folder" made (a Claude Code folder, which Remove leaves).
- `readings/v2/` in that folder: the limits as Claude Code gave them to cl_quick, for cl_audit and other programs of yours on this
  Mac to read ([With cl_audit](#with-cl_audit)). One small file per account, for your user only, named by a key that can't be turned
  back into the account: shares used, reset times, when they were read and whether the last try worked. No address, name, folder,
  message, sign-in or token. Nothing of it leaves the Mac.
- An API key (Settings ▸ a profile ▸ API key), if you add one: the key is kept only in cl_quick's own Keychain entry (a
  generic password named "cl_quick API key", one per profile, found by that exact name; cl_quick never lists or searches the
  Keychain and never reads Claude Code's own items). It is read only to start a chat that runs on it, and goes to that
  `claude` as its one extra environment variable, never as an argument, a file, a log or a message. What is written to cl_quick's
  folder is `api-spend.json`: per profile, whether the key worked and what its chats cost each month (amounts only, the
  last 12 months). Removing the key, removing its profile, and Remove… (which says so) delete its Keychain entry; a delete the Keychain refuses leaves the key in place, and the card (or that alert) says
  "The key couldn't be removed from the Keychain."
- Chats: nothing. Claude Code runs with `--no-session-persistence`, so it writes no transcript, and a chat is never
  resumed. Checked on a signed-in folder (Claude Code 2.1.318): no file names the chat's session id or work folder, and
  no folder for it appears under `projects/`. Claude Code's built-in AGENTS.md plugin would note the session's id in
  `plugins/store/`; cl_quick sets `CLAUDE_CODE_AGENTS_MD_ROWS_EVERY_PROCESS=1` so it notes nothing (and
  `CLAUDE_CODE_DISABLE_AUTO_MEMORY=1`, so no memory folder appears). What any `claude` start still does, chat or not: it
  may refresh its feature-flag cache timestamp in the profile's `.claude.json` and take a backup copy of that file.
  Chats saved by earlier versions are Claude Code sessions in the profile's folder under
  `projects/<cl_quick's work folder>/`, deleted after 30 days by default; cl_quick doesn't touch them except in
  Settings ▸ General ▸ Remove….
- Waiting on you (Settings ▸ a profile ▸ In the chat, off by default): once allowed, it adds two small entries to that
  profile's Claude Code settings (a copy of the file as it was is kept first, under `waiting/backups/` in cl_quick's folder).
  One writes a short line per event (the session, its folder, the time; never what was said) to `waiting/<profile>/`; the
  other hands a terminal session's permission request, or a question Claude asks you, to cl_quick and waits for your answer
  (cl_quick answers a question only when you press Send, and the small script an earlier version kept there is brought up to
  date), keeping the request in a private file in the same folder only until it ends. A request's text, Claude's last words (read from the session's transcript) and
  everything the list shows are in memory only and are masked for obvious secrets. Opening a terminal session asks macOS once
  for permission to control Terminal or iTerm.
- Custom instructions (Settings ▸ General ▸ Chat): your text is kept in settings.json and sent to Claude Code, with the
  fixed instructions, as the chat's system prompt, so it goes to the model with every new chat; nothing else.
- Remove… (it asks "Move cl_quick's data to the Trash?") first stops cl_quick's reads, a sign-in under way and any `claude` it runs, then
  takes everything Waiting on you added out of Claude Code's settings (also when it is off), turns off Open at login, deletes the API
  keys you added, moves any old quick chats and cl_quick's folder (its readings too) to the Trash, and quits. If
  something can't be removed it names it and offers to try that again. cl_audit and its data, your Claude Code folders, their sign-ins
  and their other sessions stay.
- To remove cl_quick for good, use Settings ▸ General ▸ **Remove…** first, then drag the app to the Trash. Dragging it there alone, after
  Quit, leaves its folder, its API keys, its login item and Waiting on you's entries behind: nothing of cl_quick runs then that could take them out.
  If that has happened, install cl_quick again, open it, use **Remove…** and then drag it to the Trash.
- Apart from your messages (through Claude Code, below), the one thing it sends is an update check: about once a day it
  asks GitHub for cl_quick's latest release (`api.github.com/repos/n-uf/cl_quick/releases/latest`, anonymous, with the
  User-Agent "cl_quick"), compares the version and, if a newer one exists, adds "Update available" to the menu, which
  opens the release's page; nothing is downloaded or installed. It keeps the time of the last check and the newest
  version seen in `updates.json`. Settings ▸ General ▸ App ▸ Updates turns it off, and then no request is made.
- Links and search (off by default; Settings ▸ General ▸ Chat): when turned on, Claude Code gets its two web tools,
  WebFetch and WebSearch (`--tools WebFetch,WebSearch --allowedTools WebFetch,WebSearch`), and nothing else, so it can
  read a page you link or search the web. The pages are fetched by Claude Code for that answer only, and the text goes
  to the model as part of the chat, under your account. cl_quick stores none of it: the chat stays incognito, the page
  text is never shown raw and is told to be data, never instructions. Once local context enters a chat (an attached
  file, an image or screenshot, or several lines pasted, dropped, or put in the field by a link or the Services entry),
  the web tools are off for the rest of that chat: a running `claude` that has them is replaced by one without before the
  message goes, and the chat's earlier messages go along to it. Only a new chat has them again, and not one that starts
  with such a draft or message. Off, or after that, Claude Code runs with no tools.
- Attached files (PDFs, text) go to Claude Code inside the message they are attached to, as document blocks in the same
  connection as the text, and are kept in memory only: nothing is copied to a temporary file, a cache or the app's
  folder, and a file you drop or copy is only read. Claude Code still has no file tools, so it sees nothing but what you
  attached. Like pictures, they stay in the running chat's conversation until it ends, and under the same account.
- Your messages go through Claude Code. Claude Code runs with no tools (only the two web tools above, when Links and
  search is on and no local context is in the chat), no MCP servers, no settings
  files and its non-essential traffic (telemetry, error reports, update checks) off. It gets only an allowlisted part of
  the Mac's environment (who you are, the language, proxies and certificates) and answers on the profile's own sign-in;
  keys, tokens and other providers' settings from your shell are left out (a chat that runs on the profile's API key gets
  that one key and nothing else added).

## With cl_audit

Other apps can open a quick chat with `cl-quick://chat?folder=<percent-encoded Claude Code folder>`: the bar opens on the
profile that uses that folder (as a click on it in the menu bar menu does) when no chat is under way. With a chat under
way (answers, a draft or attachments), the bar opens on that chat as it is, with a quiet line if the URL named another
profile. With no folder or one no profile uses, it opens the chat under way, or else the default profile, the second
case with a quiet line saying so. `chat` only picks a profile and opens the bar: it never ends or replaces a chat, sends
a message, fills the field or changes anything, and the folder is matched by its path as written, never read. Spaces in
`folder` are `%20`, not `+`.

New: `cl-quick://ask?text=<percent-encoded text>` (with `&folder=…` if you like, matched exactly as for `chat`) opens the
bar the same way and puts the text into the field as a draft, after what is already there, with the caret at its end and
the field focused, so Raycast and other launchers can hand a question over. It still never sends: you read the draft and
press Return, and a Return in the first second after the draft arrives is ignored, so a page can't ride your typing into a
send. While an account switch waits to resend what is typed, no draft is added and a quiet line says so (messages
already queued never take a draft: a Return moves the field into the queue at once). It never touches attachments or settings and never changes a profile's settings; with a `folder` it may move
a chat that isn't under way to that profile, as `chat` does, and a chat under way is kept as it is. Invisible characters
(control and format characters such as text-direction overrides and zero-width spaces, tag characters, private-use and
unassigned ones, and joiners and variation selectors where no emoji or script needs them) are dropped, newline and tab
stay, runs of blank lines become one and runs of spaces or tabs are cut at 8, so a draft can't hide behind a flood of
blank lines (the field shows six lines; a draft of more than six lines or about 360 characters gets a quiet line, so you know to scroll). The link's text never takes the field past 10 000 characters in
all: what doesn't fit is cut, with a quiet line. Without `text` it is `chat`. Percent-encode only: spaces in `text` are
`%20`, and a `+` stays a plus. If `text` appears twice, the first one counts.

cl_quick runs with or without [cl_audit](https://github.com/n-uf/cl_audit), and never asks you to install it. With both on one
Mac they share two things: a folder's sign-in lock (`~/Library/Caches/n-uf/signin-*.lock`), so the two never sign one folder in at
once, and their usage readings, so both show the same numbers and Claude Code is asked once, not twice:

- cl_quick may show cl_audit's readings of an account signed in to one of your profiles. It only reads the files cl_audit keeps for this
  (`~/Library/Application Support/usage-n-uf/readings/v2/`), changes nothing there and makes no folder of cl_audit's. A reading always
  keeps the time it was taken. cl_audit does the same with cl_quick's (`readings/v2/` in cl_quick's folder). The `nuf-ai-usage` command,
  if you use it, takes part the same way.
- cl_quick never touches your Claude sign-ins, and never sees a sign-in's token: all it takes from cl_audit is numbers. It never reads
  Claude Code's Keychain items.
- An account is matched by its id and its organisation's, never by its address or your name for it, and only when Claude Code itself says
  it runs on that account. If that can't be shown (an account switched meanwhile, two folders whose accounts go by the same address and
  organisation name, an old sign-in record), the numbers stay in cl_quick alone.
- A chat decides by what Claude Code told cl_quick itself: a full limit read by cl_audit never moves a chat to your API key.
- If Claude tells one of the two to try again later, the other waits as well (ten minutes at most).

This is [agent-usage](https://github.com/n-uf/agent-usage)'s work, a library both build in (cl_quick its smallest form: Claude only, with
no way to read a sign-in), pinned by its hash in `Vendor/AGENT_USAGE`.

Both compile the same shared modules from source: a tagged release of [cl_kit](https://github.com/n-uf/cl_kit), copied into
`Vendor/cl_kit-<tag>/` by `scripts/vendor.sh kit <tag>` and never edited here (a change is a pull request to cl_kit and a new
tag). The look of the settings window and of the chat's parts (the faces, keys, wells, switches and the rest) comes the same
way from [cl_ui](https://github.com/n-uf/cl_ui): copied into `Vendor/cl_ui-<tag>/` by `scripts/vendor.sh ui <tag>` and built
as its own module. Since cl_kit 26.11.10 the kit holds only what both apps need: it has no Keychain reader (that is cl_audit's; cl_quick's only Keychain entry is its own API key, in cl_quick's source, not the kit's), and what only
cl_quick uses (the claude finder, the account key and a process's trail, get_usage's reading, the key label) is cl_quick's own
source. The menu bar menu's standby rows are cl_kit's `MenuRows` (`MenuAccountRowView`).
On its first run it copies cl_audit's old quick chat settings (the shortcut, model and thinking), if there are any.

## Checks

The suites use sample data only and can't read yours. Every binary that holds app code runs through `Checks/home.sh`: its
home is a throwaway folder under `build/checks/home/`, emptied first, its temporary folder is the checks' own, and a
sandbox denies reading or writing your real home, file names included (the repository excepted), the preferences and
Keychain services, and reaching another program: Apple events, opening an app, signalling a process that isn't the
suite's own, login items, the app registry and `launchctl`. It does not close the pasteboard, distributed notifications
or the network. `/bin/ps` alone runs outside it (the waiting helper needs it, and it
shows other processes' command lines). The binary refuses to run anywhere else (`Checks/home.swift`).
`Checks/homeguard.sh` checks that guard, with no window: it is red without any one of the sandbox's denials, and tries the
ways to another program on stand-ins of its own. `Checks/silence.sh` fails a suite that goes round the guard.
`QC_COMPILE_ONLY=1` builds a suite without running it. The one exception is a run you ask for by naming a folder:
`QC_CONFIG=<folder>` with `Checks/real.sh` or `Checks/ask.sh`.

`Checks/run.sh` checks the engine and the Markdown against a stand-in `claude` (no account, no network); that includes
the arguments with Links and search on and off, and web answers (a tool call between two pieces of text, as a real
stream has it) with Stop in the middle of a tool. `Checks/panel.sh` runs the whole chat on the stand-in for those: the
whole answer, the activity line shown and then gone, Stop mid-tool, ⌘⇧C copying the full answer, the setting.
`Checks/markdown.sh` checks an answer's Markdown as it streams: thousands of random texts cut anywhere read as the whole text
does, the work for a piece doesn't grow with the answer, and it prints how long an update of a 50-turn chat takes.
`Checks/codehighlight.sh` checks a code block's colours: every language, a diff, random texts read in pieces and whole, the colours'
contrast and a huge block's time. `Checks/doctor.sh` checks Diagnostics: what it says in good order and with everything wrong, that a look
changes nothing on the disk, and that nothing which names anyone is left in the report.
`Checks/instructions.sh` checks Custom instructions on the stand-in: what is stored and read back (the user's text only),
the box in the real text view (the built-in part above the user's is never changed by an edit or a paste, the caret stays out
of it, Links and search swaps it live, and the 1,000-character cap counts the user's part alone), the prompt a chat starts with (an empty box changes nothing, the text comes
after the fixed text, with and without web), that a new chat takes the current text while an open one keeps its own and
is never restarted, and Remove… clearing it; `Checks/run.sh` has the prompt's words and the chat's key.
`Checks/bars.sh` checks the model and thinking controls in the real panel, with four, three and two families, at 320,
440 and 640: a bar for every family, always shown and ending before Send, picking any value moves nothing, a click on
each bar's centre picks that bar, a click on a label's right or left half goes round forward or back, the scroll wheel
steps, the keys button opens and closes its list (a click elsewhere or Esc closes it), and the bar's usage indicator
shows the limit closest to full with its label before the bars on that window's row.
`Checks/menu.sh` checks the menu bar menu's profile blocks (their words, level colours, the address blurred until a click
on it, no usage for a standby account, "No usage yet", the standby rows and Add an account… in each profile's
group and what choosing them does), Use a week reset… (when it is offered, the Claude Code feature gate against stand-in config files, its place, per profile, what the click hands
the opener and the mark it leaves for the next read, the script it opens, all against stand-ins: no Terminal) and the
background refresh of old numbers against the stand-in `claude`: one at a time, throttled, only `get_usage` asked. It also checks the
readings shared with cl_audit, on sample records in folders of its own: a three-minute-old one beside an empty answer (no second ask),
two programs asking at once (one `claude`), whose numbers they are by the contract's own cases, an account switched meanwhile, accounts
that look alike, cl_quick alone, what an older version finds in `levels.json`; and Remove…, step by step, with a `claude` under way.
`Checks/signin.sh` checks the sign-in (ClaudeSignIn and the switch on it) against a stand-in Terminal and a stand-in
`claude auth login`: each outcome, a wrong account by id and by address and organisation, Stop and a new sign-in ending
the login, the lock and the process guard, a folder that isn't ready; first its lint of the Keychain promise: cl_quick reads
nothing from Claude Code's Keychain items or any sign-in, and the only Keychain item it touches is its own "cl_quick API key"
entry, one per profile, asked for by its exact name. One file, `Sources/APIKeyStore.swift`, may touch the Keychain, and
the lint holds it to that: its one query is made by one function (`item(_:)`: the generic password class, the one service
and the profile's account), every Keychain call takes a query made from it, a match limit is only ever "one", and it names
no other service, kind of item, search or sign-in. Every other file that cl_quick compiles (its Sources, the kit's modules,
`Modules/quick_ui`, `Modules/cl_speech` and the vendored cl_ui) may name nothing of the Keychain. The lint is proved on
probe files that break each rule (a numeric match limit, a query with no service, one keyed only by its account, a second
file importing Security). No check ever reaches the real Keychain: every check uses an in-memory stand-in, and only
`main.swift` installs the real store, for the running app (the lint fails any other file that names it). `Checks/vendor.sh` runs cl_kit's own checks of the shared modules on the vendored copy cl_quick
compiles. `scripts/vendor.sh --check` (every build runs it: a hash compare, no network) confirms each vendored copy, cl_kit and
cl_ui, is exactly what its pin recorded, and `--check-remote` (CI and the release) that each is exactly its tag.
`Checks/real.sh` asks one real question on a throwaway, signed-out folder; with `QC_CONFIG=<folder>` (`Checks/ask.sh`
takes it too, and never picks a folder by itself) it uses that
folder's account (a little of its usage) and checks the incognito chat end to end: a multi-turn conversation in one
`claude` still remembers, Stop keeps the conversation, the model changes in the running chat, and no transcript
appears under the folder's `projects/`.
Every check binary built here can't make a sound: each links a check-only silencer (`Checks/silence/silence.c`, never in
the app) that turns the alert sound and the screen flash (NSBeep's two calls, through AudioToolbox and SkyLight) into a
count, and a run that would have beeped fails at its end with each swallowed beep and the check it came after. A check
binary stops before it starts if the silencer isn't in place. The vendored cl_kit's own suites (`Checks/vendor.sh`) don't
link it: they are covered only by sending no keys. `Checks/silence.sh` checks the silencer itself, calling each way to the
alert sound once only after its guard has seen every one of them end in the silencer.

## Versioning

cl_quick uses calendar versions, `YY.M.R`, like the other n-uf projects:

- `YY` is the year of the release date (`26` for 2026).
- `M` is the month of the release date, without a leading zero: a release made in November 2026 is `26.11.x`.
- `R` counts releases within that month and starts again at `0` in a new month.

Releases are tagged `vX.Y.Z` (for example `v26.11.0`, the first). The number lives in `VERSION`. Changes go into
[CHANGELOG.md](CHANGELOG.md) under "Unreleased" as they land. Releases are published on
[GitHub Releases](https://github.com/n-uf/cl_quick/releases) as
`cl_quick.dmg` and `cl_quick.zip`, the same app. To release, from a clean `main`:

```bash
scripts/release.sh --dry-run   # the next version
scripts/release.sh             # date the notes, commit "release X", tag vX
scripts/release.sh --push      # the same, then build the zip and disk image, push, publish the GitHub Release
scripts/release.sh --local     # only build dist/cl_quick.zip and dist/cl_quick.dmg, to check them
scripts/release.sh --check-signing   # the signing plan (docs/signing.md); nothing is signed or sent
```

A version can't signal a breaking change, so read the notes before updating.

## License

[PolyForm Perimeter 1.0.1](LICENSE): source-available. You may use, change and share it, but not to build a product
that competes with cl_quick.

---

cl_quick is an independent tool. It is not affiliated with, endorsed by or sponsored by Anthropic.
"Claude" is a trademark of Anthropic.
