# Inkwell — agent notes

Native macOS mail client (Swift Package, SwiftUI + AppKit). No Xcode project.

## Build & verify
- Build: `swift build -c release` (~45 s). App bundle: `./scripts/bundle.sh` → `build/Inkwell.app`.
- Self-test: `INKWELL_HOME=/tmp/ink-selftest .build/release/Inkwell --selftest` (must end with "All checks passed").

## UI screenshots (no real mail, no network)
1. Seed a demo mailbox: `python3 scripts/seed_demo.py /tmp/ink-demo`
2. Render: `INKWELL_HOME=/tmp/ink-demo INKWELL_SNAPSHOT=/tmp/shot INKWELL_APPEARANCE=light .build/release/Inkwell`
   (`dark` for dark mode). Writes `/tmp/shot-1-inbox.png` … `-9-compose.png`, then quits.
   `INKWELL_SNAPSHOT_SET=readme` renders only the inbox, one open email and the notch popups;
   `INKWELL_SNAPSHOT_SELECT="Q4 print"` picks that email by subject. `INKWELL_SNAPSHOT_PREFIX=dark-` prefixes file names.
   `INKWELL_SNAPSHOT_PAGE=subscriptions` (with the readme set) renders the Subscriptions page and the ⌘K palette.
   README images: readme set with `SELECT="Q4 print"` → `screenshots/readme/{light,dark}-inbox.png` (from `*-code-email.png`).
- Never point `INKWELL_HOME` at the user's real `~/Library/Application Support/Inkwell`.

## Design system (UI/Theme.swift)
- Neutral light/dark. Toolbar + sidebar sit on `Theme.chrome*`; content sits in `Card`s.
- The accent is only for: unread dots/times, active tab, selected sidebar icon, inbox badge, flags,
  "Needs reply", your own bubbles, Send/Copy. Use `\.accent`, `\.accentText` (text on a soft accent wash),
  `\.accentDeep` (own bubbles). Everything else uses neutral tokens.
- Dark mode uses outlines (`Theme.edge`, hairlines) instead of grey fills.
- `Color(hex:)` accepts `#RRGGBB` and `#RRGGBBAA`.
- Secondary text tokens (`muted`, `faint`, `chromeMuted`, `chromeFaint`) are ≥4.5:1 on their surface; `Theme.dynamic`
  takes optional `hcLight`/`hcDark` for "Increase contrast".
- Per-list facts (day headers, codes, summary counts) live in `MailStore.listMeta`, computed in `computeList` off the main
  thread — don't recompute them in row bodies.
- Window background "Dither" (`UI/DitherBackground.swift`): Paper Shaders' dithering warp ported to Metal (Apache-2.0,
  credit kept in the file). Animated `MTKView` at 20 fps that pauses when the app is inactive, the window is hidden, Reduce
  Motion or Low Power Mode is on; otherwise a still frame rendered off screen. Snapshots always use the still path
  (bitmap snapshots can't see Metal layers).
