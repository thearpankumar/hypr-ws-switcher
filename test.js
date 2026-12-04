// Self-check for Model.js: node test.js
const fs = require("fs"), assert = require("assert")
const M = {}
new Function("exports", fs.readFileSync(__dirname + "/Model.js", "utf8").replace(".pragma library", "") +
  "\nexports.move=move;exports.parseState=parseState;exports.buildCards=buildCards;exports.columnsFor=columnsFor;exports.cardWidthFor=cardWidthFor;exports.indexOfWorkspace=indexOfWorkspace;exports.liftAction=liftAction;exports.markCaptures=markCaptures")(M)

// 8 cards, 5 wide: row 0 = 0..4, row 1 = 5..7
assert.strictEqual(M.move(0, 8, 5, 1, 0), 1)
assert.strictEqual(M.move(0, 8, 5, -3, 0), 0)        // clamp left
assert.strictEqual(M.move(4, 8, 5, 5, 0), 4)         // clamp right
assert.strictEqual(M.move(4, 8, 5, 0, 1), 7)         // short last row clamps col
assert.strictEqual(M.move(7, 8, 5, 0, -1), 2)
assert.strictEqual(M.move(2, 8, 5, 0, 9), 7)         // clamp down
assert.strictEqual(M.move(0, 0, 5, 1, 1), 0)
assert.strictEqual(M.columnsFor(3), 3)
assert.strictEqual(M.columnsFor(5), 5)
assert.strictEqual(M.columnsFor(6), 3)
assert.strictEqual(M.columnsFor(7), 4)
assert.strictEqual(M.columnsFor(10), 5)
assert.strictEqual(M.columnsFor(12), 4)
// 1920x1200 screen: 10 cards in 5 columns must fit the width
const w10 = M.cardWidthFor(10, 1700, 1000, 16, 80, 20, 300, 120)
assert.ok(w10 * 5 + 16 * 4 <= 1700, "fits width")
assert.strictEqual(M.cardWidthFor(2, 1700, 1000, 16, 80, 20, 300, 120), 300)   // capped at max
// many rows: height limits it
const w20 = M.cardWidthFor(20, 1700, 600, 16, 80, 20, 300, 120)
const rows20 = Math.ceil(20 / M.columnsFor(20))
assert.ok(rows20 * ((w20 - 20) * 10 / 16 + 80) + 16 * (rows20 - 1) <= 600 || w20 === 120, "fits height")

assert.deepStrictEqual(M.parseState("7 move -2 1\n"), { seq: 7, phase: "move", col: -2, row: 1 })
assert.strictEqual(M.parseState(""), null)
assert.strictEqual(M.parseState("x move 1 1"), null)

const cards = M.buildCards([
  { workspaceId: 3, workspaceName: "3", appId: "chromium", title: "a" },
  { workspaceId: 1, workspaceName: "1", appId: "foot", title: "x" },
  { workspaceId: 3, workspaceName: "3", appId: "chromium", title: "b" },
  { workspaceId: -98, workspaceName: "special:s", appId: "foot", title: "y" },
])
assert.deepStrictEqual(cards.map(c => c.id), [1, 3])
assert.strictEqual(cards[1].apps.length, 1)
assert.strictEqual(cards[1].windows.length, 2)
assert.strictEqual(M.indexOfWorkspace(cards, 3), 1)
assert.strictEqual(M.indexOfWorkspace(cards, 9), 0)
// lift rules
assert.strictEqual(M.liftAction(false, false), "pin")    // first swipe up, lift: stays open
assert.strictEqual(M.liftAction(true, false), "commit")  // hold, move, lift: switch
assert.strictEqual(M.liftAction(true, true), "commit")   // moved away and back to current: commit (closes)
assert.strictEqual(M.liftAction(false, true), "close")   // open, swipe again without moving: close
// live preview cap
{
  const cs = [{ windows: [{}, {}, {}] }, { windows: [{}, {}] }]
  assert.strictEqual(M.markCaptures(cs, 4), 5)
  assert.deepStrictEqual(cs.flatMap(c => c.windows.map(w => w.capture)), [true, true, true, true, false])
}
console.log("ok")
