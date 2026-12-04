import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Workspace switcher. hypr/ws-switcher.lua (loaded by Hyprland) turns a 3-finger swipe
// into grid steps in a state file; this shows the workspaces that hold windows,
// with live window previews, and follows the steps.
//
// Lift after moving the selection: switch to it. Lift without moving: the grid
// stays open (pinned); swipe again to move the selection and lift to switch, or
// swipe and lift again without moving to close it. The pointer is never used.
// Esc closes it, and arrows + Enter work as a keyboard fallback.
Item {
  id: root

  // Only the private per-user runtime dir, never shared /tmp: events read from a
  // place others can write would let them drive the switcher. Nothing is watched
  // until runtimeCheck (below) confirms the same checks the Lua writer makes.
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || ""
  property bool runtimeTrusted: false
  readonly property string statePath: runtimeTrusted ? runtimeDir + "/omarchy-ws-switcher" : ""

  property bool opened: false
  property bool pinned: false
  // Held back for a moment so a quick flick (handled in the Lua) never flashes it.
  property bool revealed: false
  property var cards: []
  property int selected: 0
  property int activeId: -1
  property int lastSeq: -1
  property int lastCol: 0
  property int lastRow: 0
  // Whether the grid was already pinned open when this swipe began.
  property bool pinnedAtStart: false
  // Whether the selection changed at any point during this swipe.
  property bool movedThisGesture: false
  // Pinned with no swipe or key for a while: previews stop capturing and keep
  // their last frame until the next swipe or key.
  property bool idle: false
  readonly property bool previewsLive: opened && !idle
  // Live previews at most; other windows show their app icon.
  readonly property int maxLivePreviews: 12

  readonly property int columns: Model.columnsFor(cards.length)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function snapshot() {
    var windows = []
    var tops = Hyprland.toplevels.values
    for (var i = 0; i < tops.length; i++) {
      var t = tops[i]
      var ws = t.workspace
      if (!ws) continue
      var ipc = t.lastIpcObject || {}
      windows.push({
        workspaceId: ws.id,
        workspaceName: ws.name,
        appId: t.wayland && t.wayland.appId ? t.wayland.appId : (ipc["class"] || ""),
        title: t.title || ipc.title || "",
        toplevel: t,
        monitor: ws.monitor
      })
    }
    var cards = Model.buildCards(windows)
    Model.markCaptures(cards, maxLivePreviews)
    return cards
  }

  function open() {
    Hyprland.refreshToplevels()
    var monitor = Hyprland.focusedMonitor
    activeId = monitor && monitor.activeWorkspace ? monitor.activeWorkspace.id : -1
    cards = snapshot()
    selected = Model.indexOfWorkspace(cards, activeId)
    pinned = false
    revealed = false
    idle = false
    opened = cards.length > 0
    if (opened) revealTimer.restart()
  }

  function close() {
    revealTimer.stop()
    opened = false
    // Destroys the previews: a ScreencopyView keeps capturing while it exists.
    cards = []
    pinned = false
    idle = false
    watchdog.stop()
    idleTimer.stop()
  }

  // Any swipe or key while pinned wakes the previews.
  function wake() {
    idle = false
    if (pinned) idleTimer.restart()
  }

  function commit(index) {
    var card = cards[index]
    close()
    if (card && card.id !== activeId)
      Hyprland.dispatch('hl.dsp.focus({ workspace = "' + card.id + '" })')
  }

  function step(dCol, dRow) {
    selected = Model.move(selected, cards.length, columns, dCol, dRow)
  }

  function onState(text) {
    var s = Model.parseState(text)
    if (!s || s.seq === lastSeq) return
    var first = lastSeq < 0
    lastSeq = s.seq
    if (first) return // the line that was there when the shell started

    var begins = s.phase === "start" || s.phase === "move"
    // Events can coalesce, so a move may arrive without its start.
    if (s.phase === "start" || (s.phase === "move" && !opened)) {
      if (!opened) open()
      lastCol = 0
      lastRow = 0
      pinnedAtStart = pinned
      movedThisGesture = false
    }
    if (!opened) return
    wake()

    if (begins) {
      if (!pinned) watchdog.restart()
      var before = selected
      step(s.col - lastCol, s.row - lastRow)
      if (selected !== before) movedThisGesture = true
      lastCol = s.col
      lastRow = s.row
    } else if (s.phase === "end") {
      var action = Model.liftAction(movedThisGesture, pinnedAtStart)
      if (action === "commit") commit(selected)
      else if (action === "close") close()
      else { pinned = true; watchdog.stop(); idleTimer.restart() }
    } else if (s.phase === "close" || s.phase === "flick" || !pinned) {
      close()
    }
  }

  // The dir must be ours and 0700, like the Lua writer checks; an existing state
  // file must be a regular file (not a link), ours, and not group/other-writable.
  Process {
    id: runtimeCheck
    running: root.runtimeDir.charAt(0) === "/"
    command: ["sh", "-c", [
      'd=$1; f=$d/omarchy-ws-switcher;',
      '[ "$(stat -c "%u %a" -- "$d" 2>/dev/null)" = "$(id -u) 700" ] || exit 1;',
      'if [ -L "$f" ]; then exit 1; fi;',
      '[ -e "$f" ] || exit 0;',
      '[ -f "$f" ] && [ "$(stat -c %u -- "$f")" = "$(id -u)" ] && [ $(( 0$(stat -c %a -- "$f") & 022 )) -eq 0 ]'
    ].join(' '), "sh", root.runtimeDir]
    onExited: function(code) { root.runtimeTrusted = code === 0 }
  }

  FileView {
    path: root.statePath
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.onState(text())
  }

  Timer {
    id: idleTimer
    interval: 2000
    onTriggered: if (root.pinned) root.idle = true
  }

  Timer {
    id: revealTimer
    interval: 120
    onTriggered: root.revealed = true
  }

  // A finish that never arrives (Hyprland reload mid-swipe) must not leave it up.
  Timer {
    id: watchdog
    interval: 10000
    onTriggered: if (!root.pinned) root.close()
  }

  // Icons: the same scan the dock uses (app icons in the XDG icon dirs and
  // pixmaps, SVG first), since themed lookup misses hicolor-only web app icons.
  property var iconIndex: ({})
  property var pendingIconIndex: ({})

  // Bounded: 10 s, icon-theme depth only, at most 20000 entries.
  Process {
    running: true
    command: ["timeout", "10", "bash", "-c", [
      'dirs="$HOME/.icons $HOME/.local/share/icons";',
      'IFS=":"; for d in ${XDG_DATA_DIRS:-/usr/local/share:/usr/share}; do dirs="$dirs $d/icons"; done; unset IFS;',
      '{',
      '  for base in $dirs; do',
      '    [[ -d $base ]] && find "$base" -maxdepth 5 -path "*/apps/*" \\( -name "*.svg" -o -name "*.png" \\) 2>/dev/null;',
      '  done;',
      '  find /usr/share/pixmaps -maxdepth 1 \\( -name "*.svg" -o -name "*.png" \\) 2>/dev/null;',
      '} | head -n 20000 | awk \'/\\.svg$/ { print; next } { png[++n] = $0 } END { for (i = 1; i <= n; i++) print png[i] }\''
    ].join(' ')]
    stdout: SplitParser {
      onRead: function(line) {
        var path = String(line || "").trim()
        var file = path.slice(path.lastIndexOf("/") + 1)
        var name = file.slice(0, file.lastIndexOf("."))
        if (name && root.pendingIconIndex[name] === undefined) root.pendingIconIndex[name] = path
      }
    }
    onExited: root.iconIndex = root.pendingIconIndex
  }

  // Icons come only from desktop-entry metadata or the icon dirs scanned above.
  // The app id is set by the window itself, so it is only ever a plain name:
  // never a path.
  function iconFor(appId) {
    var entry = appId ? DesktopEntries.heuristicLookup(appId) : null
    if (entry && entry.icon && entry.icon.charAt(0) === "/") return Util.fileUrl(entry.icon)
    var name = entry && entry.icon ? entry.icon : appId
    if (!name || name.indexOf("/") >= 0 || name.indexOf("..") >= 0) return ""
    var found = root.iconIndex[name]
    return found ? Util.fileUrl(found) : Quickshell.iconPath(name, true)
  }

  function labelFor(app) {
    var entry = app.appId ? DesktopEntries.heuristicLookup(app.appId) : null
    return entry && entry.name ? entry.name : (app.appId || app.title)
  }

  // Every colour comes from the theme, so it follows `omarchy theme set`.
  readonly property color textColor: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent
  readonly property color base: Commons.Color.background

  readonly property int pad: Style.space(18)
  readonly property int gap: Style.space(16)
  readonly property int cardPad: Style.space(10)
  // Largest card (up to 300) that keeps the whole grid on screen.
  readonly property int cardWidth: Model.cardWidthFor(cards.length,
    overlay.width * 0.94 - pad * 2, overlay.height * 0.88 - pad * 2, gap,
    cardPad * 3 + headerHeight, cardPad * 2, Style.space(300), Style.space(140))
  readonly property int previewHeight: Math.round((cardWidth - cardPad * 2) * 10 / 16)
  readonly property int headerHeight: Style.space(26)
  readonly property int iconSize: Style.space(18)
  readonly property int frameRadius: Style.space(26)
  readonly property int cardRadius: Style.space(18)
  readonly property int previewRadius: Style.space(12)

  property Region passThrough: Region {}

  OverlayWindow {
    id: overlay
    shown: root.opened && (root.revealed || root.pinned)
    // Keys only once it stays open (Esc, arrows + Enter as a fallback).
    shownKeyboardFocus: root.pinned ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-ws-switcher"
    // Fingers only: the pointer never reaches the grid, clicks go to what is below.
    mask: root.passThrough

    Item {
      anchors.fill: parent
      focus: root.pinned
      Keys.onPressed: function(event) {
        root.wake()
        var key = Util.readingKey ? Util.readingKey(event) : event.key
        if (key === Qt.Key_Escape) root.close()
        else if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) root.commit(root.selected)
        else if (key === Qt.Key_Left) root.step(-1, 0)
        else if (key === Qt.Key_Right) root.step(1, 0)
        else if (key === Qt.Key_Up) root.step(0, -1)
        else if (key === Qt.Key_Down) root.step(0, 1)
        else return
        event.accepted = true
      }
    }

    // Glassy panel: translucent theme background, hairline border.
    Rectangle {
      id: frame
      anchors.centerIn: parent
      width: grid.width + root.pad * 2
      height: grid.height + root.pad * 2
      radius: root.frameRadius
      color: Util.alpha(root.base, 0.92)
      border.width: 1
      border.color: Util.alpha(root.textColor, 0.10)

      Grid {
        id: grid
        x: root.pad
        y: root.pad
        columns: root.columns
        spacing: root.gap

        Repeater {
          model: root.cards

          Item {
            id: card
            required property var modelData
            required property int index
            readonly property bool isSelected: index === root.selected
            readonly property var monitor: modelData.windows.length ? modelData.windows[0].monitor : null

            width: root.cardWidth
            height: root.cardPad + root.headerHeight + root.cardPad + root.previewHeight + root.cardPad

            // Accent glow behind the selected card.
            MultiEffect {
              source: cardFill
              anchors.fill: cardFill
              visible: card.isSelected
              shadowEnabled: true
              shadowColor: root.accent
              shadowBlur: 1.0
              shadowOpacity: 0.75
              blurMax: 40
              autoPaddingEnabled: true
            }

            Rectangle {
              id: cardFill
              anchors.fill: parent
              radius: root.cardRadius
              color: card.isSelected
                ? Qt.tint(Util.alpha(root.base, 0.95), Util.alpha(root.accent, 0.16))
                : Util.alpha(root.textColor, 0.045)
              border.width: card.isSelected ? Math.max(2, Style.space(2)) : 1
              border.color: card.isSelected ? root.accent : Util.alpha(root.textColor, 0.09)
            }

            // Big number, app icons, window count.
            Item {
              id: header
              x: root.cardPad
              y: root.cardPad
              width: parent.width - root.cardPad * 2
              height: root.headerHeight

              Rectangle {
                id: numberChip
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(root.headerHeight, number.implicitWidth + Style.space(12))
                height: root.headerHeight
                radius: Style.space(8)
                color: card.isSelected ? Util.alpha(root.accent, 0.20) : "transparent"

                Text {
                  id: number
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: card.modelData.name
                  font.family: Style.font.family
                  font.pixelSize: Style.font.heading
                  font.bold: true
                  color: root.textColor
                }
              }

              Row {
                anchors.left: numberChip.right
                anchors.leftMargin: Style.space(8)
                anchors.right: pill.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(6)
                clip: true

                Repeater {
                  model: card.modelData.apps.slice(0, 4)

                  Image {
                    required property var modelData
                    width: root.iconSize
                    height: root.iconSize
                    sourceSize.width: root.iconSize * 2
                    sourceSize.height: root.iconSize * 2
                    source: root.iconFor(modelData.appId)
                    asynchronous: true
                  }
                }
              }

              Rectangle {
                id: pill
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: count.implicitWidth + Style.space(16)
                height: Style.space(20)
                radius: height / 2
                color: Util.alpha(root.textColor, 0.06)
                border.width: 1
                border.color: card.modelData.id === root.activeId ? Util.alpha(root.accent, 0.8) : Util.alpha(root.textColor, 0.14)

                Text {
                  id: count
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: strings.tn("windows", card.modelData.windows.length).arg(card.modelData.windows.length)
                  font.family: Style.font.family
                  font.pixelSize: Style.font.bodySmall
                  color: root.textColor
                }
              }
            }

            // The workspace in miniature: every window where it sits on its monitor.
            Rectangle {
              id: preview
              x: root.cardPad
              y: header.y + header.height + root.cardPad
              width: parent.width - root.cardPad * 2
              height: root.previewHeight
              radius: root.previewRadius
              color: Qt.darker(root.base, 1.25)
              border.width: 1
              border.color: Util.alpha(root.textColor, 0.08)

              readonly property int inset: Style.space(8)
              readonly property real monX: card.monitor ? card.monitor.x : 0
              readonly property real monY: card.monitor ? card.monitor.y : 0
              readonly property real monW: card.monitor && card.monitor.scale ? card.monitor.width / card.monitor.scale : 1920
              readonly property real monH: card.monitor && card.monitor.scale ? card.monitor.height / card.monitor.scale : 1200
              readonly property real fit: Math.min((width - inset * 2) / monW, (height - inset * 2) / monH)

              Item {
                width: preview.monW * preview.fit
                height: preview.monH * preview.fit
                anchors.centerIn: parent
                clip: true

                Repeater {
                  model: card.modelData.windows

                  Item {
                    id: win
                    required property var modelData
                    readonly property var ipc: modelData.toplevel ? modelData.toplevel.lastIpcObject : null
                    readonly property var at: ipc && ipc.at ? ipc.at : [0, 0]
                    readonly property var size: ipc && ipc.size ? ipc.size : [preview.monW, preview.monH]

                    x: (at[0] - preview.monX) * preview.fit
                    y: (at[1] - preview.monY) * preview.fit
                    width: Math.max(1, size[0] * preview.fit)
                    height: Math.max(1, size[1] * preview.fit)

                    Rectangle {
                      anchors.fill: parent
                      radius: Style.space(4)
                      color: Util.alpha(root.textColor, 0.06)
                      border.width: 1
                      border.color: Util.alpha(root.textColor, 0.12)
                    }

                    // Shown until the live capture has a frame.
                    Image {
                      anchors.centerIn: parent
                      visible: !shot.hasContent
                      width: Math.min(parent.width, parent.height) / 2
                      height: width
                      sourceSize.width: 64
                      sourceSize.height: 64
                      source: root.iconFor(win.modelData.appId)
                      asynchronous: true
                    }

                    ScreencopyView {
                      id: shot
                      anchors.fill: parent
                      captureSource: root.opened && win.modelData.capture && win.modelData.toplevel ? win.modelData.toplevel.wayland : null
                      live: root.previewsLive
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  }
}
