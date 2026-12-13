// Verifies what releasing the modifier of a held gesture does
// (lib/switcher.js).
// Run with: node --test tests/switcher.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/switcher.js", import.meta.url)

/** Loads the module as QML does: `.pragma library` is a QML directive that node does not understand. */
function loadSwitcher() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const switcher = loadSwitcher()

test("Super + Tab pressed once and released leaves the grid open", () => {
  assert.equal(switcher.staysOpenOnRelease("grid", 1), true)
})

test("holding Super and pressing Tab again picks the marked window on release", () => {
  assert.equal(switcher.staysOpenOnRelease("grid", 2), false)
  assert.equal(switcher.staysOpenOnRelease("grid", 5), false)
})

test("Alt + ` always picks the window on release", () => {
  assert.equal(switcher.staysOpenOnRelease("single", 1), false)
  assert.equal(switcher.staysOpenOnRelease("single", 3), false)
})
