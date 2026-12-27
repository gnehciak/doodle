# Doodle

Draw on the Mac screen. Made for Sidecar mirroring, so an Apple Pencil on the iPad writes over whatever the Mac shows (pressure changes the pen width).

    ./build.sh --install            # build, copy to /Applications, open
    ./build.sh --install --cursor   # same, but start without taking the mouse

Menu bar app. Drawings stay on screen while you use the Mac.

Hold Shift to keep lines at 45° and boxes square.

Drag the toolbar from anywhere on it: it snaps to the top, bottom or a side and folds into a circle in a corner. Tap the circle to open it again. It starts small, with the pointer, pen, highlighter, eraser, laser and three colours; tap the colour in use to change it. Tap any tool again for its options (type, size and so on). The arrows button switches to the full toolbar and back.

Double tap on the Apple Pencil switches between the eraser and the tool you were using (turn on double tap in System Settings › Displays › iPad).

The full toolbar chooses what draws besides the Apple Pencil: nothing else, fingers on the iPad (macOS 27 and iPadOS 27), the Mac pointer or both. The same choices are in the menu bar. Whatever does not draw keeps working the Mac. Anything but both needs Accessibility; until that is granted everything draws.

Updates: `./release.sh` publishes a GitHub release. Copies in /Applications check every three hours (or menu bar › Check for Updates), only accept a build signed with the same key, and swap it in when nothing is drawn or at quit. The key lives in `.signing`, which is not in git.

Save Picture writes a PNG of the screen to the Desktop (macOS asks for Screen Recording the first time).

`DOODLE_SNAPSHOT=<folder> build/Doodle.app/Contents/MacOS/Doodle` draws a sample with every tool and writes PNGs without opening a window.
