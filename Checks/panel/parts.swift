// The panel suite's parts, in the order they run (Checks/shard.swift, Checks/panel/main.swift): what a share of the suite is made
// of. A part begins where main.swift puts the panel in the state it wants (`enter`), so a share may begin with any of them;
// blocks that count on what the one before them left stay in one part. A new block joins the part it stands in; a new part needs
// a place where nothing before it is counted on, a line here and `part("<name>")` round its blocks (Checks/shard.sh holds the two
// to each other).
//
// Seconds: from the time stamps in the log of a whole run on GitHub's macos-26 (run 51262431206, 3469 checks, about 16 minutes);
// window, keys against pictures, and preview, scroll and pages among themselves are estimates (that log has no line where they
// meet). A share prints how long each of its parts took: put those numbers here when they are far off.

let panelParts = [
    CheckPart(name: "window", seconds: 60),          // the cursor, the address, the mic, the shortcut, limits, readings
    CheckPart(name: "keys", seconds: 130),           // ⌘V in the bar, the digit keys, the sizes and places, the opener's presets
    CheckPart(name: "pictures", seconds: 250),       // ⌘⇧C, pictures and files attached and sent, links and search
    CheckPart(name: "preview", seconds: 52),         // the Preview window and its loopback probe
    CheckPart(name: "scroll", seconds: 110),         // following the end, the edge handles, the navigation keys
    CheckPart(name: "pages", seconds: 100),          // html pages in place, the picture viewer, the attach row
    CheckPart(name: "waiting", seconds: 113),        // Waiting on you's views, picture chips, the chat tools, find, the queue, the API key
    CheckPart(name: "voice", seconds: 149),          // Waiting on you's logic, voice input, hold to talk, the camera key, the list's fit
]
