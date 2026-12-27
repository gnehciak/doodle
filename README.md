# Doodle

Draw on the Mac screen. Made for Sidecar mirroring, so an Apple Pencil on the iPad writes over whatever the Mac shows (pressure changes the pen width).

    ./build.sh --install            # build, copy to /Applications, open
    ./build.sh --install --cursor   # same, but start without taking the mouse

Menu bar app. ⌃⌥D switches between drawing and using the Mac from anywhere. Drawings stay on screen while you use the Mac.

Keys while drawing: V use the Mac, P pen, H highlighter, E eraser, L line, A arrow, R box, O oval, T text, S sticker, N number, F spotlight, X laser, M move, 1–9 colour, [ ] size, ⌘Z undo, ⇧⌘Z redo, ⌫ clear, Esc back to the Mac. Shift keeps lines at 45° and boxes square.

Updates: `./release.sh` publishes a GitHub release. Copies in /Applications check every three hours (or menu bar › Check for Updates), only accept a build signed with the same key, and swap it in when nothing is drawn or at quit. The key lives in `.signing`, which is not in git.

Save Picture writes a PNG of the screen to the Desktop (macOS asks for Screen Recording the first time).

`DOODLE_SNAPSHOT=<folder> build/Doodle.app/Contents/MacOS/Doodle` draws a sample with every tool and writes PNGs without opening a window.
