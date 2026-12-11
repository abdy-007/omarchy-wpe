// node --test tests/
const test = require("node:test")
const assert = require("node:assert/strict")
const Model = require("../Model.js")

const LIB = "/steam/steamapps"
const list = [
  { id: "beach", dir: LIB + "/common/wallpaper_engine/projects/defaultprojects/beach", title: "Beach", type: "scene", hidden: false },
  { id: "111", dir: LIB + "/workshop/content/431960/111", title: "Night Rain", type: "video", hidden: true },
  { id: "222", dir: LIB + "/workshop/content/431960/222", title: "Rain Car", type: "video", hidden: false },
  { id: "dino", dir: LIB + "/common/wallpaper_engine/projects/defaultprojects/dino", title: "Dino Run", type: "scene" }
]

test("main view leaves hidden wallpapers out", () => {
  assert.deepEqual(Model.view(list, "", false).map(w => w.id), ["beach", "222", "dino"])
})

test("hidden view shows only hidden wallpapers", () => {
  assert.deepEqual(Model.view(list, "", true).map(w => w.id), ["111"])
})

test("filter text applies inside each view", () => {
  assert.deepEqual(Model.view(list, "rain", false).map(w => w.id), ["222"])
  assert.deepEqual(Model.view(list, "rain", true).map(w => w.id), ["111"])
  assert.deepEqual(Model.view(list, "beach", true), [])
})

test("a missing hidden flag counts as not hidden", () => {
  assert.ok(Model.view(list, "dino", false).length === 1)
})

test("countHidden counts each view", () => {
  assert.equal(Model.countHidden(list, true), 1)
  assert.equal(Model.countHidden(list, false), 3)
})

test("withHidden flips one wallpaper without touching the input", () => {
  const out = Model.withHidden(list, list[0].dir, true)
  assert.equal(out[0].hidden, true)
  assert.equal(list[0].hidden, false, "input left alone")
  assert.equal(out[0].title, "Beach", "other fields copied")
  assert.strictEqual(out[2], list[2], "untouched entries shared")
  assert.deepEqual(Model.view(out, "", true).map(w => w.id), ["beach", "111"])
  assert.equal(Model.withHidden(list, list[1].dir, false)[1].hidden, false)
})

test("without drops one wallpaper", () => {
  const out = Model.without(list, list[0].dir)
  assert.deepEqual(out.map(w => w.id), ["111", "222", "dino"])
  assert.equal(list.length, 4)
})

test("isBundled spots Wallpaper Engine's own projects", () => {
  assert.equal(Model.isBundled(list[0]), true)
  assert.equal(Model.isBundled(list[1]), false)
  assert.equal(Model.isBundled(null), false)
})

test("parseList keeps the hidden flag from wpe.sh list", () => {
  const parsed = Model.parseList(JSON.stringify({ active: {}, wallpapers: [{ dir: "/a", hidden: true }] }))
  assert.equal(parsed.ok, true)
  assert.equal(parsed.wallpapers[0].hidden, true)
})

test("filter still ignores the hidden flag (old callers)", () => {
  assert.equal(Model.filter(list, "").length, 4)
})
