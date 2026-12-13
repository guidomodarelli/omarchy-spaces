// Verifies the desktops bar of the window picker (lib/spaces.js): which
// desktops it shows, the slot of the "+", the Hyprland commands and which
// desktop is under the pointer.
// Run with: node --test tests/spaces.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/spaces.js", import.meta.url)

/** Loads the module as QML does: `.pragma library` is a QML directive that node does not understand. */
function loadSpaces() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const spaces = loadSpaces()
const plain = value => JSON.parse(JSON.stringify(value))

test("shows the monitor desktops in order and the + after the last one", () => {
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

test("the desktop being shown counts even if Hyprland does not list it yet", () => {
  const result = spaces.spacesFor([{ id: 1, monitor: "HDMI-A-1" }], "HDMI-A-1", 2)
  assert.deepEqual(plain(result).map(space => space.id), [1, 2, 3])
})

test("a second monitor uses its own block and numbers from 1", () => {
  const result = spaces.spacesFor([{ id: 11, monitor: "DP-1" }, { id: 12, monitor: "DP-1" }], "DP-1", 12)
  assert.deepEqual(plain(result).map(space => [space.id, space.slot]), [[11, 1], [12, 2], [13, 3]])
})

test("with the last slot taken the + goes to the first gap, and with no room there is no +", () => {
  const withGap = spaces.spacesFor([1, 2, 10].map(id => ({ id, monitor: "HDMI-A-1" })), "HDMI-A-1", 1)
  assert.equal(withGap.at(-1).id, 3)
  assert.equal(withGap.at(-1).isNew, true)
  const full = spaces.spacesFor([1, 2, 3, 4, 5, 6, 7, 8, 9, 10].map(id => ({ id, monitor: "HDMI-A-1" })), "HDMI-A-1", 1)
  assert.equal(full.some(space => space.isNew), false)
})

test("the Hyprland commands carry the window and the desktop", () => {
  assert.equal(spaces.moveWindowCommand("0x55aa", 3),
    'hl.dsp.window.move({ workspace = "3", follow = false, window = "address:0x55aa" })')
  assert.equal(spaces.moveWindowCommand("55aa", 3), spaces.moveWindowCommand("0x55aa", 3))
  assert.equal(spaces.focusWorkspaceCommand(4), 'hl.dsp.focus({ workspace = "4" })')
  assert.equal(spaces.closeWindowCommand("0x55aa"), 'hl.dsp.window.close({ window = "address:0x55aa" })')
  assert.equal(spaces.closeWindowCommand("55aa"), spaces.closeWindowCommand("0x55aa"))
  assert.equal(spaces.removeDesktopCommand(2), "function() omarchy_spaces_desktop_remove(2) end")
  assert.equal(spaces.moveDesktopCommand(3, 1), "function() omarchy_spaces_desktop_move(3, 1) end")
  assert.equal(spaces.moveDesktopCommand(2, 2), "")
  assert.equal(spaces.addDesktopCommand("HDMI-A-1", ""), 'function() local id = omarchy_spaces_desktop_add("HDMI-A-1") end')
  assert.match(spaces.addDesktopCommand("HDMI-A-1", "0xbeef"), /omarchy_spaces_desktop_add\("HDMI-A-1"\) if id then .*address:0xbeef/)
})

test("invalid data builds no commands and injects no Lua", () => {
  assert.equal(spaces.moveWindowCommand("0xzz\") os.exit()", 3), "")
  assert.equal(spaces.moveWindowCommand("0x55aa", 0), "")
  assert.equal(spaces.closeWindowCommand("0xzz\") os.exit()"), "")
  assert.equal(spaces.closeWindowCommand(""), "")
  assert.equal(spaces.focusWorkspaceCommand(-98), "")
  assert.equal(spaces.removeDesktopCommand(0), "")
  assert.doesNotMatch(spaces.addDesktopCommand('x") os.exit() --', ""), /os\.exit\(\)/)
})

test("the desktop under the pointer comes from the bar slots", () => {
  const boxes = [{ id: 1, x: 100, y: 10, width: 200, height: 120 }, { id: 2, x: 320, y: 10, width: 200, height: 120 }]
  assert.equal(spaces.spaceAt(boxes, 150, 50), 1)
  assert.equal(spaces.spaceAt(boxes, 519, 129), 2)
  assert.equal(spaces.spaceAt(boxes, 310, 50), 0)
  assert.equal(spaces.spaceAt(boxes, 150, 400), 0)
})

test("renaming builds a command with the escaped name and reads the names file", () => {
  assert.equal(spaces.renameDesktopCommand(2, "Trabajo"), 'function() omarchy_spaces_desktop_rename(2, "Trabajo") end')
  assert.equal(spaces.renameDesktopCommand(2, 'Diseño "UX" \\ ok'),
    'function() omarchy_spaces_desktop_rename(2, "Diseño \\"UX\\" \\\\ ok") end')
  assert.doesNotMatch(spaces.renameDesktopCommand(2, 'a") os.exit() --'), /[^\\]"\) os\.exit/)
  assert.equal(spaces.renameDesktopCommand(2, "a\nb"), 'function() omarchy_spaces_desktop_rename(2, "a\\10b") end')
  assert.equal(spaces.renameDesktopCommand(0, "x"), "")
  const names = spaces.parseNames("2\tTrabajo\n5\tMúsica y más\nbasura\n")
  assert.deepEqual(plain(names), { 2: "Trabajo", 5: "Música y más" })
  assert.equal(spaces.spaceName({ id: 2, slot: 2, isNew: false }, names), "Trabajo")
  assert.equal(spaces.spaceName({ id: 3, slot: 3, isNew: false }, names), "Desktop 3", "Without a pattern, the English name")
  assert.equal(spaces.spaceName({ id: 3, slot: 3, isNew: false }, names, "Escritorio %1"), "Escritorio 3", "With the language pattern")
  assert.equal(spaces.spaceName({ id: 4, slot: 4, isNew: true }, names), "+")
})

test("when dragging a desktop, the ones in between make way", () => {
  // Dragging 0 to the slot of 2: 1 and 2 shift to the left.
  assert.deepEqual([0, 1, 2, 3].map(index => spaces.reorderShift(index, 0, 2)), [0, -1, -1, 0])
  // Dragging 3 to the slot of 1: 1 and 2 shift to the right.
  assert.deepEqual([0, 1, 2, 3].map(index => spaces.reorderShift(index, 3, 1)), [0, 1, 1, 0])
  assert.deepEqual([0, 1, 2].map(index => spaces.reorderShift(index, 1, -1)), [0, 0, 0])
})

test("fittedItemWidth keeps the preferred width while the desktops fit", () => {
  assert.equal(spaces.fittedItemWidth(4, 1872, 18, 249), 249)
})

test("fittedItemWidth shrinks every desktop so that all of them fit", () => {
  const spacing = 18
  for (const count of [8, 9, 11, 17]) {
    const width = spaces.fittedItemWidth(count, 1872, spacing, 249)
    assert.ok(width < 249, `${count} items should shrink, got ${width}`)
    assert.ok(count * width + (count - 1) * spacing <= 1872, `${count} items of ${width} px overflow`)
    const wider = width + 1
    assert.ok(count * wider + (count - 1) * spacing > 1872, `${count} items could be ${wider} px`)
  }
})

test("fittedItemWidth never returns less than one pixel", () => {
  assert.equal(spaces.fittedItemWidth(0, 1872, 18, 249), 249)
  assert.equal(spaces.fittedItemWidth(200, 100, 18, 249), 1)
})

test("a single monitor can have up to 16 desktops, several keep Omarchy's ten", () => {
  assert.equal(spaces.desktopCapacity(1), 16)
  assert.equal(spaces.desktopCapacity(0), 16)
  assert.equal(spaces.desktopCapacity(2), 10)
  const ten = Array.from({ length: 10 }, (_, index) => ({ id: index + 1, monitor: "HDMI-A-1" }))
  const afterTen = spaces.spacesFor(ten, "HDMI-A-1", 1, 16)
  assert.deepEqual(plain(afterTen.at(-1)), { id: 11, slot: 11, isNew: true, current: false })
  const sixteen = Array.from({ length: 16 }, (_, index) => ({ id: index + 1, monitor: "HDMI-A-1" }))
  const full = spaces.spacesFor(sixteen, "HDMI-A-1", 14, 16)
  assert.equal(full.length, 16)
  assert.equal(full.some(space => space.isNew), false)
  assert.deepEqual(plain(full.find(space => space.current)), { id: 14, slot: 14, isNew: false, current: true })
})

test("on a second monitor the range starts at its block and still numbers from 1", () => {
  const result = spaces.spacesFor([{ id: 11, monitor: "DP-1" }, { id: 20, monitor: "DP-1" }], "DP-1", 11, 10)
  assert.deepEqual(plain(result).map(space => [space.id, space.slot, space.isNew]), [[11, 1, false], [20, 10, false], [12, 2, true]])
})

test("the range follows the monitor's own block, not a visiting desktop with a lower number", () => {
  const workspaces = [1, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20].map(id => ({ id, monitor: "DP-1" }))
  const result = plain(spaces.spacesFor(workspaces, "DP-1", 11, 10, 1))
  assert.deepEqual(result.slice(0, 10).map(space => [space.id, space.slot]),
    [[11, 1], [12, 2], [13, 3], [14, 4], [15, 5], [16, 6], [17, 7], [18, 8], [19, 9], [20, 10]])
  assert.equal(result.some(space => space.isNew), false, "With its own block full there is no +")
  assert.deepEqual(result.at(-1), { id: 1, slot: 1, isNew: false, current: false }, "The visitor goes after its own")
  const withRoom = plain(spaces.spacesFor([{ id: 1, monitor: "DP-1" }, { id: 11, monitor: "DP-1" }], "DP-1", 11, 10, 1))
  assert.deepEqual(withRoom.map(space => [space.id, space.isNew]), [[11, false], [12, true], [1, false]])
})

test("monitorBlocks reads Omarchy's monitor state file", () => {
  const text = "0\tHDMI-A-1\tSamsung LF27\n1\t\tUnplugged one\n2\tDP-1\tDell U27\n"
  assert.deepEqual(plain(spaces.monitorBlocks(text)), { "HDMI-A-1": 0, "DP-1": 2 })
  assert.deepEqual(plain(spaces.monitorBlocks("")), {})
})

test("La vista sigue el escritorio de cada ventana al renumerar escritorios", () => {
  const current = { id: 2 }
  const neighbor = { id: 3 }
  const terminal = { workspace: current }
  const browser = { workspace: neighbor }
  const windows = [browser, terminal, { workspace: null }]

  assert.deepEqual(spaces.windowsForWorkspace(windows, 2), [terminal])
  current.id = 1
  assert.deepEqual(spaces.windowsForWorkspace(windows, 2), [])
  neighbor.id = 2
  assert.deepEqual(spaces.windowsForWorkspace(windows, 2), [browser])
  assert.deepEqual(spaces.windowsForWorkspace(windows, 3), [])
})

test("el fondo sigue al escritorio activo sin reemplazar su número", () => {
  for (const [slot, label] of [[2, "2"], [10, "0"], [16, "16"]]) {
    assert.deepEqual(plain(spaces.barIndicator(slot, slot, slot)), { label, current: true })
    assert.deepEqual(plain(spaces.barIndicator(slot, slot, 1)), { label, current: false })
  }
  // Two monitors can use the same shortcut for different desktops.
  assert.equal(spaces.barIndicator(2, 12, 2).current, false)
})

test("la barra solo ofrece escritorios abiertos en el monitor, sin el botón de creación", () => {
  const workspaces = [4, 1, 3, 2, -99].map(id => ({ id, monitor: "DP-1" }))
  workspaces.push({ id: 11, monitor: "DP-2" })
  const visibleIds = () => plain(spaces.barWorkspaceIds(workspaces, "DP-1", 1, 10, 0))
  assert.deepEqual(visibleIds(), [1, 2, 3, 4])
  workspaces.push({ id: 5, monitor: "DP-1" })
  assert.deepEqual(visibleIds(), [1, 2, 3, 4, 5])
  workspaces.shift()
  assert.deepEqual(visibleIds(), [1, 2, 3, 5])
})

test("the bar band counts the gaps between spaces, so the dragged window does not grow back in them", () => {
  const boxes = [{ id: 1, x: 100, y: 20, width: 160, height: 90 }, { id: 2, x: 280, y: 20, width: 160, height: 90 }]
  assert.equal(spaces.overSpacesBar(boxes, 150, 60), true, "Over a space")
  assert.equal(spaces.overSpacesBar(boxes, 270, 60), true, "In the gap between two spaces")
  assert.equal(spaces.overSpacesBar(boxes, 270, 300), false, "Below the bar")
  assert.equal(spaces.overSpacesBar(boxes, 50, 60), false, "Left of the first space")
  assert.equal(spaces.overSpacesBar([], 150, 60), false, "With no spaces")
})
