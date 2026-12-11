// Verifica la barra de escritorios del selector de ventanas
// (lib/spaces.js): qué escritorios muestra, el
// lugar del "+", los comandos de Hyprland y qué escritorio queda bajo el puntero.
// Correr con: node --test tests/spaces.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/spaces.js", import.meta.url)

/** Carga el módulo como QML: `.pragma library` es de QML y node no la entiende. */
function loadSpaces() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const spaces = loadSpaces()
const plain = value => JSON.parse(JSON.stringify(value))

test("muestra los escritorios del monitor en orden y el + después del último", () => {
  const result = spaces.spacesFor([
    { id: 3, monitor: "HDMI-A-1" },
    { id: 1, monitor: "HDMI-A-1" },
    { id: -98, monitor: "HDMI-A-1" },
    { id: 12, monitor: "DP-1" },
  ], "HDMI-A-1", 1)
  assert.deepEqual(plain(result), [
    { id: 1, slot: 1, isNew: false, current: true },
    { id: 3, slot: 3, isNew: false, current: false },
    { id: 4, slot: 4, isNew: true, current: false },
  ])
})

test("el escritorio que se ve cuenta aunque Hyprland todavía no lo liste", () => {
  const result = spaces.spacesFor([{ id: 1, monitor: "HDMI-A-1" }], "HDMI-A-1", 2)
  assert.deepEqual(plain(result).map(space => space.id), [1, 2, 3])
})

test("un segundo monitor usa su bloque y numera desde 1", () => {
  const result = spaces.spacesFor([{ id: 11, monitor: "DP-1" }, { id: 12, monitor: "DP-1" }], "DP-1", 12)
  assert.deepEqual(plain(result).map(space => [space.id, space.slot]), [[11, 1], [12, 2], [13, 3]])
})

test("con el último lugar ocupado el + va al primer hueco, y sin lugar no hay +", () => {
  const withGap = spaces.spacesFor([1, 2, 10].map(id => ({ id, monitor: "HDMI-A-1" })), "HDMI-A-1", 1)
  assert.equal(withGap.at(-1).id, 3)
  assert.equal(withGap.at(-1).isNew, true)
  const full = spaces.spacesFor([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(id => ({ id, monitor: "HDMI-A-1" })), "HDMI-A-1", 1)
  assert.equal(full.some(space => space.isNew), false)
})

test("los comandos de Hyprland llevan la ventana y el escritorio", () => {
  assert.equal(spaces.moveWindowCommand("0x55aa", 3),
    'hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0x55aa" })')
  assert.equal(spaces.moveWindowCommand("55aa", 3), spaces.moveWindowCommand("0x55aa", 3))
  assert.equal(spaces.focusWorkspaceCommand(4), 'hl.dsp.focus({ workspace = "4" })')
  assert.equal(spaces.removeDesktopCommand(2), "function() omarchy_spaces_desktop_remove(2) end")
  assert.equal(spaces.moveDesktopCommand(3, 1), "function() omarchy_spaces_desktop_move(3, 1) end")
  assert.equal(spaces.moveDesktopCommand(2, 2), "")
  assert.equal(spaces.addDesktopCommand("HDMI-A-1", ""), 'function() local id = omarchy_spaces_desktop_add("HDMI-A-1") end')
  assert.match(spaces.addDesktopCommand("HDMI-A-1", "0xbeef"), /omarchy_spaces_desktop_add\("HDMI-A-1"\) if id then .*address:0xbeef/)
})

test("los datos que no sirven no arman comandos ni inyectan Lua", () => {
  assert.equal(spaces.moveWindowCommand("0xzz\") os.exit()", 3), "")
  assert.equal(spaces.moveWindowCommand("0x55aa", 0), "")
  assert.equal(spaces.focusWorkspaceCommand(-98), "")
  assert.equal(spaces.removeDesktopCommand(0), "")
  assert.doesNotMatch(spaces.addDesktopCommand('x") os.exit() --', ""), /os\.exit\(\)/)
})

test("el escritorio bajo el puntero sale de los lugares de la barra", () => {
  const boxes = [{ id: 1, x: 100, y: 10, width: 200, height: 120 }, { id: 2, x: 320, y: 10, width: 200, height: 120 }]
  assert.equal(spaces.spaceAt(boxes, 150, 50), 1)
  assert.equal(spaces.spaceAt(boxes, 519, 129), 2)
  assert.equal(spaces.spaceAt(boxes, 310, 50), 0)
  assert.equal(spaces.spaceAt(boxes, 150, 400), 0)
})

test("renombrar arma un comando con el nombre escapado y lee el archivo de nombres", () => {
  assert.equal(spaces.renameDesktopCommand(2, "Trabajo"), 'function() omarchy_spaces_desktop_rename(2, "Trabajo") end')
  assert.equal(spaces.renameDesktopCommand(2, 'Diseño "UX" \\ ok'),
    'function() omarchy_spaces_desktop_rename(2, "Diseño \\"UX\\" \\\\ ok") end')
  assert.doesNotMatch(spaces.renameDesktopCommand(2, 'a") os.exit() --'), /[^\\]"\) os\.exit/)
  assert.equal(spaces.renameDesktopCommand(2, "a\nb"), 'function() omarchy_spaces_desktop_rename(2, "a\\10b") end')
  assert.equal(spaces.renameDesktopCommand(0, "x"), "")
  const names = spaces.parseNames("2\tTrabajo\n5\tMúsica y más\nbasura\n")
  assert.deepEqual(plain(names), { 2: "Trabajo", 5: "Música y más" })
  assert.equal(spaces.spaceName({ id: 2, slot: 2, isNew: false }, names), "Trabajo")
  assert.equal(spaces.spaceName({ id: 3, slot: 3, isNew: false }, names), "Desktop 3", "Sin patrón, el nombre en inglés")
  assert.equal(spaces.spaceName({ id: 3, slot: 3, isNew: false }, names, "Escritorio %1"), "Escritorio 3", "Con el patrón del idioma")
  assert.equal(spaces.spaceName({ id: 4, slot: 4, isNew: true }, names), "+")
})

test("al arrastrar un escritorio, los del medio le abren paso", () => {
  // Arrastrando el 0 hasta el lugar del 2: el 1 y el 2 corren a la izquierda.
  assert.deepEqual([0, 1, 2, 3].map(index => spaces.reorderShift(index, 0, 2)), [0, -1, -1, 0])
  // Arrastrando el 3 hasta el lugar del 1: el 1 y el 2 corren a la derecha.
  assert.deepEqual([0, 1, 2, 3].map(index => spaces.reorderShift(index, 3, 1)), [0, 1, 1, 0])
  assert.deepEqual([0, 1, 2].map(index => spaces.reorderShift(index, 1, -1)), [0, 0, 0])
})
