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

test("Super + Tab una vez alterna la grilla al soltar Super", () => {
  assert.equal(switcher.togglesGridOnRelease("grid", 1), true)
})

test("Varios Tab con Super sostenido confirman la ventana al soltarlo", () => {
  assert.equal(switcher.togglesGridOnRelease("grid", 2), false)
  assert.equal(switcher.togglesGridOnRelease("grid", 5), false)
})

test("Alt + ` siempre confirma la ventana al soltar Alt", () => {
  assert.equal(switcher.togglesGridOnRelease("single", 1), false)
  assert.equal(switcher.togglesGridOnRelease("single", 3), false)
})
