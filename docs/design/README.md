# Design notes

Sketches and design pages for cl_quick, kept as single self-contained HTML files. Open one in a browser. They use
sample addresses only (alex@example.com and the like); no real accounts appear in them.

A sketch shows what was proposed at the time. The app and the CHANGELOG say what shipped.

## Current

- [api-key-sketch.html](api-key-sketch.html): an API key on a profile, so quick chats can also run on the Console's API credit
  (the Ultra plan includes $200 a month for a linked Console organization). Where it lives in Settings (A: its own card under
  Accounts; B: a row in the Accounts list), the chat window (the "API key" tag, the one quiet note, "Use the API key" on the
  limit-full stop), the menu bar line ("API key · $12.40 this month") and what changes. Proposed 2026-12-15, picked: layout A. The key
  is kept in cl_quick's own Keychain entry, never in a file; the shared library is unchanged (cl_quick adds the key itself
  after the library has made the run's environment), so cl_audit is not affected. Operator's answers, built differently from
  the sketch: with "When the plan's limit is full", free ways on come first (a chat moves to the key by itself only when no
  Ask on … and no Switch to … is offered; otherwise the usual stop shows them, with "Use the API key" beside), and a profile
  with no key shows the card as one compact row ("Add key" opens the paste field in place).
- [usage-pace-harmonize-sketch.html](usage-pace-harmonize-sketch.html): make the usage menu look and behave like cl_audit's
  (the operator thinks cl_audit's double bar is better). At real size, dark, on sample states. Today (build 890) against
  H (recommended: cl_audit's pace look in the menu: the chip right after the name in cl_audit's shape and colours, the 3 pt
  time bar 3 pt above the used bar; the menu needs 390 pt against about 402 today, no extra height, the row still fits:
  3 + 3 + 5 = 11 of 16 pt) and H2 (the chip on a second line, the menu stays 308 pt but 32 pt taller), with the hard
  cases (just reset, no reset time, 100%, old numbers). Second section: old numbers, S (recommended: cl_audit's way, hatched
  bars, dim numbers, the amber age in the header, one amber "Numbers from 14:02 · the last read failed" line, the muted
  "Updated 14:02 · 12 min ago" line, and the amber triangle with the age on the menu bar icon), with what cl_quick can and
  cannot say (it did not know why a refresh failed; it now says three reasons: Claude Code had no new numbers, no answer from Claude Code, or the general failure). A table of the rules both apps share and which side moves. Ends with
  the exact reply words (Harmonize H, Harmonize H2, Keep 890, Stale S, Keep old grey). Proposed 2026-12-06, not approved
  yet.
- [usage-pace-sketch.html](usage-pace-sketch.html): pace in the usage menu. Each limit (5-hour, Week) shows the share used
  but not whether you use it faster than time passes. Three looks at real size in the profile block, on three states
  (on pace, ahead of pace, room to spare): A (recommended: a thin 2 pt time bar above the thick used bar, A1 bars only,
  A2 plus "ahead of pace" at the end of the line only when ahead), B (one bar with a marker and a chip, cl_audit's Pace
  look), C (the double bar plus a projection tick). Five hard cases (just reset, no reset time, 100%, no 5-hour limit,
  stale reading). Same words and the same plus or minus 10 point thresholds as cl_audit; the shared elapsed share would
  move into cl_kit's ProfileCore later. Ends with the exact reply words (Pace A1, A2, B, C). Proposed 2026-12-05, not
  approved yet.
- [waiting-empty-list-sketch.html](waiting-empty-list-sketch.html): "Waiting on you" opens and looks empty (4 finished
  sessions, the list says only "Nothing needs you", the Finished chip is an outline and Clear all does nothing). Three
  fixes at real size in the 520 pt chat window, strip and opened list: A (recommended: with nothing that needs you the
  list shows the finished rows, the Finished chip is lit, Clear all clears them; with an ask present it stays as today),
  B (keep the filter, the empty line gets a "Show 4 finished" key), C (one list in two parts, a Finished section that
  folds open, the chips only counts). A note on making an off chip read as a toggle (a check when on). Ends with the
  exact reply words. Proposed 2026-12-04, not approved yet.
- [next-features-sketch.html](next-features-sketch.html): four features the operator picked, one page with four sections,
  at real size in the 520 pt chat window and the 600 pt Settings card. (1) Allow and Deny from the keyboard in "Waiting
  on you": keys A (recommended, ⌘↩ Allow and ⌘⌫ Deny on an opened, fully visible request, a held ⌘↩ for warned
  requests, hints only on the chosen row), B (arm, then confirm), C (single letters, not recommended). (2) Answering a
  session's question from cl_quick: the feasibility facts for Claude Code 2.1.335 with sources (feasible, tried live
  with both the before-tool and the permission-request hook), then answer A (a form in the opened row, then Send,
  recommended), B (option keys on the closed row), C (Open and Copy question, also the fallback). (3) A fixed voice
  language: language A (one pop-up with On this Mac and macOS Dictation languages, recommended), B (only languages
  cl_quick can fix), C (A plus a switch on the mic); where A (on the engine line, the Chat page keeps its height) or
  where B (a second line, shorter Instructions box); how the mic shows the language. (4) Hold to talk, send on release:
  hold A (hold ⌘D, recommended), B (fn/Globe), C (a key you choose); release, Esc and the visuals; one switch in
  General ▸ App. Each section ends with the exact reply words. `src/build-next-features.py` builds it (with
  `src/sketch-base.css` and `src/sketch-symbols.svg`). Proposed 2026-12-03, not approved yet.
- [waiting-on-you-actions-sketch.html](waiting-on-you-actions-sketch.html): "Waiting on you", placement B (the slim
  strip in the chat) with the list opening right in the chat and keys on the rows. Round 2: Open is on every row, and
  Deny and Allow are extra keys on a permission row only (order Open · Deny · Allow, recommended); a click on a row
  opens it in place with the context the helper really gets (the whole command, edit, new file, address or tool, Claude's
  own description, why it asks from the transcript, the folder and mode; a question's options; a finished turn's last
  answer), in boxes capped at six lines with Show all; an Ask Claude key puts the request into the chat as a quoted
  block with a ready question and shows the answer. Twelve realistic cases collapsed and opened (a 34-line script, a
  long one-liner with a masked token, force push and rm -rf with a warning tag, a 40-line edit, a new file, a long
  address, a connected service's tool, a plan, 3 questions of 4 options, a long free-text question, a long last answer,
  several requests from one session), where each part comes from, and the privacy decision with a recommendation.
  Still there: the strip closed, Allow sent / Allowed / gone, answered in the session or timed out, many rows, nothing
  waiting and the first-run offer, a question answered from the list (possible, documented, not the main design), what
  Open can bring forward, cloud and SSH rows, Deny without a reason, and the keyboard. Proposed 2026-12-02, revised
  2026-12-02, not approved yet.
- [inline-picture-anchors-sketch.html](inline-picture-anchors-sketch.html): a pasted or dropped picture gets an inline
  chip in the typing field's text at the caret, as in T3 Code (a tiny rounded thumbnail, the name and the size in muted
  text, in a pill with a hairline border); removing the picture removes its chip. A (recommended): the thumbnail row
  stays and each picture also has its chip, hover lights the pair, the thumbnail's ✕ or Delete after the chip removes
  both; B: chips only, no row, a click opens the viewer and the thumbnail turns into a small ✕ on hover. Each at real
  size in the 520 pt chat window (one picture, two, hover, one removed), the sent message in the chat, and what
  Claude receives (words and pictures in the written order). Proposed 2026-12-01; A picked 2026-12-01.
- [picture-viewer-tools-style-sketch.html](picture-viewer-tools-style-sketch.html): the picture viewer's tools in the
  ✕'s look, with the new Cancel key beside it. A (recommended): the tools capsule in the ✕'s capsule look (#1C1C1A,
  28 pt keys, the same hover and press fills and corner), ✕ and Cancel in their own capsule at the right; B: one
  capsule from the tools to the ✕; C: no capsules, a solid strip with plain keys. Each at real size in the 520 pt
  viewer (rest, hover a tool, pencil on, with marks), plus A at 900 pt, and today's strip as the reference.
  Proposed 2026-12-01; A picked 2026-12-01.
- [picture-viewer-zoom-polish-sketch.html](picture-viewer-zoom-polish-sketch.html): the picture viewer's toolbar and
  growth: O picked, one window with a clear top strip (capsule and ✕), the panel growing with the zoom. Proposed 2026-12-01; O with lit keys V1 (clay icon, neutral highlight) picked
  and built 2026-12-01.
- [picture-viewer-layout-sketch.html](picture-viewer-layout-sketch.html): the picture viewer (lightbox) without the empty
  margins: the ✕ alone in the panel's top right corner, a horizontal toolbar on top (A, recommended) or at the bottom
  (B) for a landscape picture, a vertical one on the right for a portrait (C), the rule for a square (D), where the
  colour card opens (E) and how a zoomed picture pans; each at real size in the 520 × 520 bar and the 520 × 680 chat
  window. Proposed 2026-11-30; superseded by picture-viewer-zoom-polish-sketch.html (O), which was built.
- [waiting-on-you-sketch.html](waiting-on-you-sketch.html): "Waiting on you", the Claude Code sessions on this Mac that
  wait for you (a permission, a question, a finished turn), in cl_audit's approved words and the same cl_kit 26.11.12
  feature. Shared pieces (the row's words, the Allow dialog and its blocked answers, Settings ▸ the profile) and three
  placements at real size: A, a section in each profile's menu plus an amber count on the menu-bar icon (recommended);
  B, a slim strip in the chat that opens a small list; C, its own key opening a floating list (later). Each with empty,
  one, several and first-run states. Proposed 2026-11-30, not approved yet. B picked 2026-12-02, with the list in the
  chat and actions: see waiting-on-you-actions-sketch.html.
- [limit-resets-sketch.html](limit-resets-sketch.html): week resets in cl_quick, in cl_audit's decided words. R1 (works
  now, no token): from 80 % of the week (95 % since cl_kit 26.11.11, one threshold with cl_audit) a "Use a week reset…"
  item opens Claude Code's own `/limit-reset` in Terminal, with no count. R2 (later): ↺2 after the bubble, "· 2 resets" on the Week line, "Use a week reset (2 left)…" and the
  app's dialog, once Claude Code gives cl_quick the resets. Proposed 2026-11-29; R1 picked 2026-11-29 and built (it
  opens `/limit-reset weekly`); R2 not built.
- [settings-strip-width-sketch.html](settings-strip-width-sketch.html): the Settings strip (General, profile tiles,
  APP / CHAT) reaches the window's right edge as cl_audit's does; tiles keep their width, left-aligned; today vs
  proposed, plus wrapping in a narrow window. Proposed 2026-11-22; built (26.11.2: "Settings' strip of tiles reaches
  the window's right edge, as in cl_audit").
- [chat-tools-sketch.html](chat-tools-sketch.html): four chat tools and two helpers, six states at real size: find in
  chat (⌘F, a slim bar with "2 of 5" and ▲ ▼), quick actions (Explain, Shorter, Ask about this) floating above a
  selection, the quoted selection in the field, read aloud in an answer's footer, ↑ to recall the last message, and
  the right-click menu with Copy chat as Markdown; plus a light variant of the find bar. Proposed 2026-11-21; built
  in 26.11.1: find in chat (⌘F), the Explain / Shorter / Ask about this quick actions, Read aloud, ↑ recall, and Copy
  chat as Markdown (⌥⇧⌘C).
- [chat-navigation-sketch.html](chat-navigation-sketch.html): the chat's new navigation, six states at real size: no
  forced scrolling, the floating ▲ ▼ ↓ control (New mark while text arrives), ⤒ in an answer's footer, the keys list
  with Thinking and Model on ⌥⌘ arrows, and the Shortcut row's new presets with the ⌥Space note. Proposed 2026-11-21;
  built in 26.11.1: no forced scrolling, the Jump to latest button, ▲ ▼ ↓ and ⤒ (as edge handles and in an answer's
  footer), the three-page keys list and the new Shortcut presets with the ⌥Space note. Changed on the way: Thinking and
  Model went on the fn arrows, not ⌥⌘ arrows.
- [chat-settings-instructions-sketch.html](chat-settings-instructions-sketch.html): Settings ▸ General split into
  App and Chat, and the Instructions row (the built-in text and your own, one document with jump links). Option E,
  the track with a raised key under the tiles, approved 2026-11-21.

- [inline-preview-sketch.html](inline-preview-sketch.html): an html code block in an answer shows its rendered
  page in place: Code | Page switch, open-big and copy in the block's header; five states (page by default, code
  chosen by the model, a tall page that scrolls inside its block, a still picture with a muted "still" tag, and
  streaming with no switch yet) plus a light variant. Proposed 2026-11-21; built in 26.11.1 (the Code | Page
  switch, ⤢ and Copy in the block's header, the page shown by default).

## App sketches

- [menubar-usage-sketch.html](menubar-usage-sketch.html): the account in use's usage in the menu every time it
  opens (M1–M3: grey last known, read again at once), and in the menu bar icon itself (I1–I5: colour only, the
  bubble filling up, two bars, a number, a ring). Proposed 2026-11-21; M2 and I2 picked 2026-11-23 and built (the icon
  shows the fuller limit; no setting for the plain bubble).

- [menu-accounts-sketch.html](menu-accounts-sketch.html): the menu showing which accounts a profile holds (standby
  rows, Add an account…).
- [add-account-no-address-sketch.html](add-account-no-address-sketch.html): Add an account… without asking for an
  address (the browser's claude.ai account is the one added): A, one click starts the sign-in, or B, a short check
  first; and how it ends (a new account, the same one back, one already on standby, one in use on another profile).
  Proposed 2026-12-11; option A picked 2026-12-11 and built.
- [model-controls-sketch.html](model-controls-sketch.html): the chat's model and thinking controls, four ideas.
- [compact-controls-sketch.html](compact-controls-sketch.html): small chat controls that open on hover.
- [chat-window-design.html](chat-window-design.html): the chat window, redesigned.
- [settings-rethought-sketch.html](settings-rethought-sketch.html): Settings, re-thought (the tile strip, General
  and profiles).
- [own-app-sketch.html](own-app-sketch.html): the quick chat as its own app, apart from cl_audit.

## Other pages

- [delivery-analysis.html](delivery-analysis.html): where cl_quick's delivery time went in one day (worker hours, two
  items from ask to installed, the longest workers, one full suite run, bottlenecks ranked). Written 2026-11-21.

## Sources

[src/](src/) holds the editable source of four sketches whose published file inlines its fonts and pictures:
chat-navigation, chat-settings-instructions, settings-rethought and own-app. Edit the source, then rebuild the
published page from it. The other sketches are their own source.
