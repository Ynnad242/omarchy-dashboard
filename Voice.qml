import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris

// "Hey Kyro": runs voice.py's listener while it's switched on in Settings,
// handles what you say (lamps, purifier and music right here; anything else
// goes to the assistant like a typed question) and reads the answer out.
// Everything happens on this computer; see voice.py.
Item {
  id: v

  property var app                       // Jarvis.qml
  property var chat                      // the ChatBar
  property bool wanted: false            // switched on in Settings
  property bool talkBack: true           // read answers out loud
  property bool demo: false

  property bool checked: false
  property bool installed: false
  property bool voxtype: true
  property bool ready: false             // listening for the wake word
  property string state: ""              // "" | "listening" | "thinking"
  property string error: ""
  property var setup: ({ busy: false, step: "", pct: 0, error: "" })
  readonly property bool on: wanted && installed && ready
  readonly property string py: Quickshell.env("HOME") + "/.local/share/jarvis/voice/venv/bin/python"

  function check() { if (!statusProc.running) statusProc.running = true }
  Component.onCompleted: check()
  Process {
    id: statusProc
    command: ["python3", "-I", v.app.script("voice.py"), "status"]
    stdout: StdioCollector {
      onStreamFinished: {
        try { var j = JSON.parse(text); v.installed = j.installed === true; v.voxtype = j.voxtype === true } catch (e) {}
        v.checked = true
      }
    }
  }

  // ---- one-time setup ---------------------------------------------------------------
  function install() {
    if (installProc.running) return
    v.setup = { busy: true, step: "Starting", pct: 0, error: "" }
    installProc.running = true
  }
  Process {
    id: installProc
    command: ["python3", "-I", v.app.script("voice.py"), "install"]
    stdout: SplitParser {
      onRead: function(l) {
        var j
        try { j = JSON.parse(l) } catch (e) { return }
        if (j.ok === true) { v.setup = { busy: false, step: "", pct: 100, error: "" }; v.installed = true; v.app.setSetting("wakeWord", true) }
        else if (j.ok === false) v.setup = { busy: false, step: "", pct: 0, error: j.error || "Voice setup failed" }
        else v.setup = { busy: true, step: j.step || "", pct: j.pct || 0, error: "" }
      }
    }
    onExited: if (v.setup.busy) v.setup = { busy: false, step: "", pct: 0, error: "Voice setup stopped before it finished. Try again." }
  }
  function remove() {
    v.app.setSetting("wakeWord", false)
    removeProc.running = true
  }
  Process { id: removeProc; command: ["python3", "-I", v.app.script("voice.py"), "remove"]; onExited: { v.installed = false } }
  function installVoxtype() {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", "omarchy install dictation voxtype"])
    voxWait.count = 0; voxWait.start()
  }
  Timer { id: voxWait; property int count: 0; interval: 5000; repeat: true
          onTriggered: { v.check(); if (v.voxtype || ++count > 120) stop() } }

  // ---- the listener ----------------------------------------------------------------
  property int failures: 0
  property bool retryOk: true
  Process {
    id: listener
    command: [v.py, "-I", v.app.script("voice.py"), "listen"]
    running: v.wanted && v.installed && v.voxtype && !v.demo && v.retryOk
    stdinEnabled: true
    stdout: SplitParser {
      onRead: function(l) {
        var j
        try { j = JSON.parse(l) } catch (e) { return }
        if (j.event === "ready") { v.ready = true; v.error = ""; v.failures = 0 }
        else if (j.event === "wake") v.state = "listening"
        else if (j.event === "thinking") v.state = "thinking"
        else if (j.event === "heard") { v.state = ""; v.handle(String(j.text || "")) }
        else if (j.event === "error") v.error = String(j.error || "")
      }
    }
    onRunningChanged: if (!running) { v.ready = false; v.state = "" }
    onExited: function(code) {
      if (!v.wanted) return
      // Try again, waiting longer each time (the mic may be busy or gone).
      v.failures++
      if (!v.error) v.error = "The listener stopped"
      v.retryOk = false
      retry.interval = Math.min(60000, 3000 * v.failures)
      retry.restart()
    }
  }
  Timer { id: retry; onTriggered: v.retryOk = true }

  function say(text) {
    if (v.talkBack && listener.running && String(text).trim()) listener.write(JSON.stringify({ say: String(text) }) + "\n")
  }
  function hush() { if (listener.running) listener.write(JSON.stringify({ cancel: true }) + "\n") }

  // ---- what you said -------------------------------------------------------------------
  function reply(q, a) { v.chat.note(q, a); v.say(a) }

  readonly property var player: {
    var ps = Mpris.players ? Mpris.players.values : [], best = null, i
    for (i = 0; i < ps.length; i++) if (/spotify/i.test(String(ps[i].identity)) && ps[i].trackTitle) return ps[i]
    for (i = 0; i < ps.length; i++) if (ps[i].isPlaying) return ps[i]
    for (i = 0; i < ps.length; i++) if (ps[i].trackTitle && !best) best = ps[i]
    return best
  }

  function handle(text) {
    if (!text) return
    var s = " " + text.toLowerCase().replace(/[^a-z0-9% ]+/g, " ").replace(/\s+/g, " ").trim() + " "
    var on = / (on|start) /.test(s), off = / (off|stop) /.test(s)

    // Lamps
    if (/ (lamps?|lights?) /.test(s)) {
      var pct = /(\d{1,3}) ?(%|percent)/.exec(s), c = null, a = ""
      if (/ focus /.test(s)) { c = { on: true, kelvin: 5500, brightness: 100 }; a = "Focus lighting on." }
      else if (/ chill /.test(s)) { c = { on: true, kelvin: 2700, brightness: 40 }; a = "Chill lighting on." }
      else if (/ movie /.test(s)) { c = { on: true, color: [255, 110, 30], brightness: 12 }; a = "Movie lighting on." }
      else if (pct) { var b = Math.max(1, Math.min(100, parseInt(pct[1]))); c = { on: true, brightness: b }; a = "Lamps at " + b + " percent." }
      else if (/ (dim|dimmer|lower|down) /.test(s)) { c = { on: true, brightness: 25 }; a = "Dimmed the lamps." }
      else if (/ (bright|brighter|brighten|max|full|up) /.test(s)) { c = { on: true, brightness: 100 }; a = "Lamps at full brightness." }
      else if (off) { c = { on: false }; a = "Lamps off." }
      else if (on) { c = { on: true }; a = "Lamps on." }
      if (c) { c.cmd = "lights"; v.chat.note(text, a); v.app.voiceHome(c, a); return }
    }
    // Air purifier
    if (/ (purifier|air filter) /.test(s) && (on || off)) {
      var pa = off ? "Air purifier off." : "Air purifier on."
      v.chat.note(text, pa)
      v.app.voiceHome({ cmd: "purifier", on: !off }, pa)
      return
    }
    // Music
    var p = v.player
    if (/ (music|song|track|spotify) /.test(s) || /^ (pause|resume|play|skip|next|previous|stop) /.test(s)) {
      if (/ (what s|whats|what is) (playing|this song|this) /.test(s) || / what song /.test(s)) {
        reply(text, p && p.trackTitle ? "That's " + p.trackTitle + (p.trackArtist ? " by " + p.trackArtist : "") + "." : "Nothing's playing.")
        return
      }
      if (!p) { reply(text, "Nothing to control. Open Spotify first."); return }
      if (/ (pause|stop) /.test(s)) { if (p.canPause) p.pause(); v.chat.note(text, "Paused."); return }
      if (/ (skip|next) /.test(s)) { if (p.canGoNext) p.next(); v.chat.note(text, "Skipped."); return }
      if (/ (previous|go back|last song|back) /.test(s)) { if (p.canGoPrevious) p.previous(); v.chat.note(text, "Going back."); return }
      if (/ (play|resume|unpause) /.test(s)) { if (p.canPlay) p.play(); v.chat.note(text, "Playing."); return }
    }
    if (/^ (stop|cancel|never ?mind|shut up|be quiet|quiet) $/.test(s)) { v.hush(); return }
    // Anything else: ask the assistant, with fresh PC stats.
    v.app.freshStats(function() { v.chat.ask(text, true) })
  }
}
