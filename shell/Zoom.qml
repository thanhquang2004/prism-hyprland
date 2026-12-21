pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// Cursor zoom level (1 = off, up to 4x), set through prism_zoom() in the
// Hyprland config so the keybinds, gestures and the control center slider
// share one value.
Singleton {
    id: root

    readonly property real max: 4
    property real level: 1
    property real pending: -1

    function set(l) {
        level = Math.max(1, Math.min(max, l));
        pending = level;
        if (!push.running) push.start();
    }

    // Slider drags fire many moves: send at most one every 40 ms
    Timer {
        id: push
        interval: 40
        onTriggered: {
            if (root.pending < 0) return;
            Quickshell.execDetached(["hyprctl", "eval", "prism_zoom(" + root.pending.toFixed(3) + ")"]);
            root.pending = -1;
        }
    }

    // The binds and gestures change the level behind our back: read it back
    function refresh() { query.running = true; }
    Process {
        id: query
        command: ["hyprctl", "-j", "getoption", "cursor:zoom_factor"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const o = JSON.parse(text);
                    const v = o.float ?? o.int;
                    if (v !== undefined && root.pending < 0) root.level = Math.max(1, v);
                } catch (e) {}
            }
        }
    }

    IpcHandler {
        target: "zoom"
        function set(percent: int): void { root.set(percent / 100); }
        function reset(): void { root.set(1); }
        function state(): string { root.refresh(); return JSON.stringify({ level: root.level }); }
    }
}
