.pragma library

// Pure helpers for the switcher, kept free of QML so test.js can run them in node.

var MAX_COLUMNS = 5

// Balanced rows: as few rows as MAX_COLUMNS allows, then spread the cards
// evenly over them (6 cards = 3 + 3, not 5 + 1).
function columnsFor(count) {
  if (count <= 0) return 1
  var rows = Math.ceil(count / MAX_COLUMNS)
  return Math.ceil(count / rows)
}

// Card width that fits `count` cards in the available area. The card height
// follows from the width (header + 16:10 preview), so both limits apply.
// fixedHeight is the part of a card's height that does not scale with width.
function cardWidthFor(count, availW, availH, gap, fixedHeight, padX, maxWidth, minWidth) {
  var cols = columnsFor(count)
  var rows = Math.ceil(Math.max(1, count) / cols)
  var byWidth = (availW - gap * (cols - 1)) / cols
  var previewH = (availH - gap * (rows - 1)) / rows - fixedHeight
  var byHeight = previewH * 16 / 10 + padX
  return Math.floor(Math.max(minWidth, Math.min(maxWidth, byWidth, byHeight)))
}

// One state-file line: "<seq> <phase> <col steps> <row steps>". Null if malformed.
function parseState(text) {
  var f = String(text || "").trim().split(/\s+/)
  if (f.length < 4) return null
  var seq = parseInt(f[0], 10)
  var col = parseInt(f[2], 10)
  var row = parseInt(f[3], 10)
  if (isNaN(seq) || isNaN(col) || isNaN(row)) return null
  return { seq: seq, phase: f[1], col: col, row: row }
}

// Move the selection in a row-major grid of `count` cards, `cols` wide.
// Clamped at the edges; the last row may be short.
function move(index, count, cols, dCol, dRow) {
  if (count <= 0) return 0
  var lastRow = Math.floor((count - 1) / cols)
  var row = Math.max(0, Math.min(lastRow, Math.floor(index / cols) + dRow))
  var rowLength = Math.min(cols, count - row * cols)
  var col = Math.max(0, Math.min(rowLength - 1, index % cols + dCol))
  return row * cols + col
}

// windows: [{ workspaceId, workspaceName, appId, title, ... }]. Returns the cards:
// regular workspaces that hold at least one window, by id. `windows` keeps every
// window as given (for previews); `apps` has one entry per app.
function buildCards(windows) {
  var byId = {}
  var ids = []
  for (var i = 0; i < windows.length; i++) {
    var w = windows[i]
    if (!(w.workspaceId > 0)) continue
    var card = byId[w.workspaceId]
    if (!card) {
      card = byId[w.workspaceId] = { id: w.workspaceId, name: String(w.workspaceName || w.workspaceId), apps: [], windows: [], seen: {} }
      ids.push(w.workspaceId)
    }
    card.windows.push(w)
    var key = String(w.appId || w.title || "")
    if (card.seen[key]) continue
    card.seen[key] = true
    card.apps.push({ appId: String(w.appId || ""), title: String(w.title || "") })
  }
  ids.sort(function(a, b) { return a - b })
  return ids.map(function(id) {
    var c = byId[id]
    return { id: c.id, name: c.name, apps: c.apps, windows: c.windows }
  })
}

// Marks which windows get a live preview: the first `max`, in card order
// (`capture` true). The rest show their app icon, so a desktop with many
// windows never runs dozens of captures at once.
function markCaptures(cards, max) {
  var n = 0
  for (var i = 0; i < cards.length; i++)
    for (var j = 0; j < cards[i].windows.length; j++)
      cards[i].windows[j].capture = n++ < max
  return n
}

// What lifting the fingers does. `moved`: the selection changed at some point
// during this swipe (even if it came back to where it began); a step blocked at
// an edge, like the opening swipe up, is not a move. `pinnedAtStart`: the grid
// was already open, kept up by an earlier lift.
//   commit: switch to the selection (closes; no switch if it is the current one)
//   pin:    keep the grid open
//   close:  close without switching
function liftAction(moved, pinnedAtStart) {
  if (moved) return "commit"
  return pinnedAtStart ? "close" : "pin"
}

function indexOfWorkspace(cards, id) {
  for (var i = 0; i < cards.length; i++) if (cards[i].id === id) return i
  return 0
}
