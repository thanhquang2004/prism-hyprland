pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

// Read and change Hyprland options at runtime, on both config generations:
// 0.56 (hyprlang: `hyprctl keyword`) and 0.57+ (Lua: `hyprctl eval`).
Singleton {
    id: root

    property bool blur: true
    property string layout: "dwindle"
    property bool gameMode: false
    property var saved: ({})             // option values to restore when game mode ends

    // "decoration:blur:enabled" -> hl.config({ decoration = { blur = { enabled = v } } })
    function luaFor(path, value) {
        const parts = path.split(":");
        const lit = typeof value === "string" ? JSON.stringify(value) : String(value);
        let s = parts[parts.length - 1] + " = " + lit;
        for (let i = parts.length - 2; i >= 0; i--) s = parts[i] + " = { " + s + " }";
        return "hl.config({ " + s + " })";
    }

    function set(path, value) {
        if (Hyprland.usingLua)
            Quickshell.execDetached(["hyprctl", "eval", luaFor(path, value)]);
        else
            Quickshell.execDetached(["hyprctl", "keyword", path, String(value)]);
    }

    function setBlur(on) { blur = on; if (!Saver.on) set("decoration:blur:enabled", on); }
    function setLayout(name) { layout = name; set("general:layout", name); }

    // Game mode: strip animations, blur, shadows, gaps and rounding; remember
    // the previous values so turning it off restores them exactly.
    readonly property var gameOptions: ({
        "animations:enabled": false,
        "decoration:blur:enabled": false,
        "decoration:shadow:enabled": false,
        "general:gaps_in": 0,
        "general:gaps_out": 0,
        "decoration:rounding": 0
    })

    function setGameMode(on) {
        if (on === gameMode) return;
        gameMode = on;
        if (on) {
            for (const k in gameOptions) set(k, gameOptions[k]);
        } else {
            for (const k in saved) set(k, saved[k]);
            Saver.applyCompositor();
        }
    }

    // Snapshot current values (refreshed whenever game mode is off)
    Process {
        id: snapshot
        command: ["sh", "-c", "for o in " + Object.keys(root.gameOptions).join(" ") + " general:layout; do printf '%s\\t' \"$o\"; hyprctl -j getoption \"$o\" | tr -d '\\n'; echo; done"]
        stdout: SplitParser {
            onRead: line => {
                const [key, json] = line.split("\t");
                try {
                    const o = JSON.parse(json);
                    let v = o.int ?? o.float ?? o.bool ?? o.str ?? o.css ?? o.custom;   // 0.57: bool, css
                    if (key.endsWith("gaps_in") || key.endsWith("gaps_out"))
                        v = parseInt(String(v).trim().split(/\s+/)[0]) || 0;   // "5 5 5 5" -> 5
                    if (key === "general:layout") { root.layout = v; return; }
                    // With the saver on, Hyprland's blur is the saver's, not the user's
                    if (key === "decoration:blur:enabled" && !Saver.on) root.blur = !!v;
                    if (!root.gameMode) root.saved = Object.assign({}, root.saved, { [key]: typeof v === "number" && (key.endsWith("enabled")) ? !!v : v });
                } catch (e) {}
            }
        }
    }
    function refresh() { snapshot.running = true; }
    Component.onCompleted: refresh()

    // Focus glow: the focused window's border and shadow follow the wallpaper
    // accent; unfocused windows keep a faint border and a neutral shadow.
    readonly property color glowA: Qt.hsla(Theme.wallTone.hslHue, Math.min(Math.max(Theme.wallTone.hslSaturation, 0.6), 0.85), 0.68, 1)
    readonly property color glowB: Qt.hsla((Theme.wallTone.hslHue + 0.1) % 1, Math.min(Math.max(Theme.wallTone.hslSaturation, 0.6), 0.85), 0.74, 1)
    function hex(c, alpha) { return "rgba(" + c.toString().slice(1) + alpha + ")"; }

    function applyGlow() {
        const a = hex(glowA, "ff"), b = hex(glowB, "ff"), shadow = hex(glowA, "66");
        if (Hyprland.usingLua) {
            Quickshell.execDetached(["hyprctl", "eval",
                "hl.config({ general = { col = { active_border = { colors = { \"" + a + "\", \"" + b + "\" }, angle = 45 } } }, "
                + "decoration = { shadow = { color = \"" + shadow + "\" } } })"]);
        } else {
            Quickshell.execDetached(["hyprctl", "keyword", "general:col.active_border", a + " " + b + " 45deg"]);
            Quickshell.execDetached(["hyprctl", "keyword", "decoration:shadow:color", shadow]);
        }
    }
    onGlowAChanged: glowApply.restart()
    Timer { id: glowApply; interval: 300; onTriggered: root.applyGlow() }
    Connections {
        target: Hyprland
        function onRawEvent(event) { if (event.name === "configreloaded") glowApply.restart(); }
    }

    // Keybinds use these (they replace the old JaKooLit ChangeBlur /
    // ChangeLayout / GameMode scripts)
    IpcHandler {
        target: "hypr"
        function toggleBlur(): void { root.setBlur(!root.blur); }
        function toggleLayout(): void { root.setLayout(root.layout === "master" ? "dwindle" : "master"); }
        function toggleGameMode(): void { root.setGameMode(!root.gameMode); }
        function state(): string { return JSON.stringify({ blur: root.blur, layout: root.layout, gameMode: root.gameMode }); }
    }
}
