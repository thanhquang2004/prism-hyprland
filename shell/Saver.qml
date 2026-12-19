pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower

// Battery saver, toggled by hand (control center tile, Super+Alt+B, IPC):
//   0 off
//   1 balanced: no blur or focus glow, clock without seconds, still
//     equalizer; CPU on the balanced profile
//   2 max: as 1, plus no animations or wobble, power-saver profile and the
//     screen dimmed to 40% (the previous brightness comes back on exit)
// The level survives restarts in ~/.cache/prism/saver.json.
Singleton {
    id: root

    property int level: 0
    property int savedBrightness: -1          // percent before level 2 dimmed it
    readonly property bool on: level > 0
    readonly property var names: ["Off", "Balanced", "Max"]
    readonly property int maxBrightness: 40

    function setLevel(l) {
        l = Math.max(0, Math.min(2, l));
        if (l === level) return;
        const prev = level;
        level = l;
        applyCompositor();
        PowerProfiles.profile = level === 2 ? PowerProfile.PowerSaver : PowerProfile.Balanced;
        if (level === 2 && prev < 2) readBrightness.running = true;
        if (prev === 2 && level < 2 && savedBrightness >= 0) {
            Quickshell.execDetached(["brightnessctl", "-q", "set", savedBrightness + "%"]);
            savedBrightness = -1;
        }
        save();
    }
    function cycle() { setLevel((level + 1) % 3); }

    // Game mode owns these options while it is on; it calls this when it ends.
    function applyCompositor() {
        if (Hypr.gameMode) return;
        Hypr.set("decoration:blur:enabled", level === 0 ? Hypr.blur : false);
        Hypr.set("decoration:shadow:enabled", level === 0);
        Hypr.set("animations:enabled", level < 2);
        Hypr.set("decoration:wobble:enabled", level < 2);
    }

    // brightnessctl -m: "amdgpu_bl1,backlight,65535,100%,65535"
    Process {
        id: readBrightness
        command: ["brightnessctl", "-m", "--class=backlight"]
        stdout: StdioCollector {
            onStreamFinished: {
                const pct = parseInt((text.split("\n")[0].split(",")[3] ?? "").replace("%", ""));
                if (isNaN(pct) || root.level !== 2) return;
                if (pct > root.maxBrightness) {
                    root.savedBrightness = pct;
                    Quickshell.execDetached(["brightnessctl", "-q", "set", root.maxBrightness + "%"]);
                    root.save();
                }
            }
        }
    }

    FileView {
        id: stateFile
        path: Quickshell.env("HOME") + "/.cache/prism/saver.json"
        blockLoading: true                    // Hypr reads Saver.on at startup
        printErrors: false
        onLoaded: {
            try {
                const s = JSON.parse(text());
                root.savedBrightness = s.brightness ?? -1;
                root.level = Math.max(0, Math.min(2, s.level ?? 0));
                if (root.level > 0) reapply.restart();
            } catch (e) {}
        }
    }
    function save() { stateFile.setText(JSON.stringify({ level: level, brightness: savedBrightness }) + "\n"); }

    // Hyprland starts from its config on every (re)load: put the saver back
    Timer { id: reapply; interval: 400; onTriggered: root.applyCompositor() }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded" && root.level > 0) reapply.restart(); }
    }

    IpcHandler {
        target: "saver"
        function cycle(): void { root.cycle(); }
        function set(level: int): void { root.setLevel(level); }
        function state(): string { return JSON.stringify({ level: root.level, name: root.names[root.level], profile: PowerProfiles.profile, savedBrightness: root.savedBrightness }); }
    }
}
