.pragma library

// Desktops bar of the window picker (workspace-overview.qml), like the one in
// Mission Control: which desktops it shows and the Hyprland commands to go to
// one or send a window to it. It is pure logic, kept apart from the QML so it
// can be tested with node (tests/).

// Desktops per Omarchy monitor: each monitor has a block of ten ids
// (default/hypr/monitor-workspaces.lua).
var slotsPerMonitor = 10

/** Slot (1-10) of a desktop within its monitor's block. */
function slotOf(workspaceId) {
  return (workspaceId - 1) % slotsPerMonitor + 1
}

/**
 * Desktops of the monitor, in order, and at the end the slot of the next one
 * added with the "+" (isNew), as on a Mac: after the last one, or in the first
 * gap if the block is full up to the end. It is the same one that
 * workspace-desktops.lua picks. With no free slot there is no new desktop.
 *
 * @param {{ id: number, monitor: string }[]} workspaces Hyprland workspaces
 *   (special ones have a negative id and are ignored).
 * @param {string} monitorName Monitor of the picker.
 * @param {number} currentId Desktop currently shown on that monitor: it defines
 *   the block even if the monitor has no other desktops yet.
 * @returns {{ id: number, slot: number, isNew: boolean, current: boolean }[]}
 */
function spacesFor(workspaces, monitorName, currentId) {
  const block = Math.floor((currentId - 1) / slotsPerMonitor)
  const ids = []
  for (const workspace of workspaces) {
    if (!workspace || !(workspace.id > 0) || workspace.monitor !== monitorName) continue
    if (!ids.includes(workspace.id)) ids.push(workspace.id)
  }
  if (currentId > 0 && !ids.includes(currentId)) ids.push(currentId)
  ids.sort((left, right) => left - right)

  const spaces = ids.map(id => ({ id: id, slot: slotOf(id), isNew: false, current: id === currentId }))
  const first = block * slotsPerMonitor + 1
  const last = block * slotsPerMonitor + slotsPerMonitor
  let next = ids.length ? ids[ids.length - 1] + 1 : first
  if (next > last) {
    next = 0
    for (let id = first; id <= last; id++) {
      if (!ids.includes(id)) {
        next = id
        break
      }
    }
  }
  if (next) spaces.push({ id: next, slot: slotOf(next), isNew: true, current: false })
  return spaces
}

/** Safe Lua text for a monitor name. */
function luaString(value) {
  return '"' + String(value || "").replace(/[^A-Za-z0-9_.:-]/g, "") + '"'
}

/**
 * Hyprland command that adds a desktop to the monitor (workspace-desktops.lua)
 * and, if a window is given, sends it there without following it.
 */
function addDesktopCommand(monitorName, address) {
  const target = windowAddress(address)
  const move = target
    ? ' if id then hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = false, window = "address:' + target + '" })) end'
    : ""
  return "function() local id = omarchy_spaces_desktop_add(" + luaString(monitorName) + ")" + move + " end"
}

/**
 * Hyprland command that moves a desktop to another one's place
 * (workspace-desktops.lua), or "" if the ids are invalid or the same.
 */
function moveDesktopCommand(fromId, toId) {
  if (!(fromId > 0) || !(toId > 0) || fromId === toId) return ""
  return "function() omarchy_spaces_desktop_move(" + Math.floor(fromId) + ", " + Math.floor(toId) + ") end"
}

/** Quoted Lua text with any content escaped (UTF-8 passes through as is). */
function luaQuoted(value) {
  return '"' + String(value ?? "").replace(/[\\"]/g, match => "\\" + match)
    .replace(/[\u0000-\u001f\u007f]/g, character => "\\" + character.charCodeAt(0)) + '"'
}

/**
 * Hyprland command that gives a desktop a name (workspace-desktops.lua); an
 * empty name goes back to the default "Desktop N" name.
 */
function renameDesktopCommand(workspaceId, name) {
  if (!(workspaceId > 0)) return ""
  return "function() omarchy_spaces_desktop_rename(" + Math.floor(workspaceId) + ", " + luaQuoted(name) + ") end"
}

/** Names from the workspace-desktops.lua file (id, tab, name per line), by id. */
function parseNames(text) {
  const names = {}
  for (const line of String(text || "").split("\n")) {
    const match = /^(\d+)\t(.+)$/.exec(line)
    if (match) names[Number(match[1])] = match[2]
  }
  return names
}

/**
 * Visible name of a desktop: its own, or defaultName with its number in %1
 * ("Desktop %1" in English).
 */
function spaceName(space, names, defaultName) {
  if (!space || space.isNew) return "+"
  return (names && names[space.id]) || String(defaultName || "Desktop %1").replace("%1", space.slot)
}

/**
 * How far (in slots, -1, 0 or 1) the desktop at position index shifts while the
 * one at draggedIndex is dragged to the slot of dropIndex: the ones in between
 * make way for it, as on a Mac.
 */
function reorderShift(index, draggedIndex, dropIndex) {
  if (draggedIndex < 0 || dropIndex < 0 || index === draggedIndex) return 0
  if (draggedIndex < dropIndex && index > draggedIndex && index <= dropIndex) return -1
  if (draggedIndex > dropIndex && index >= dropIndex && index < draggedIndex) return 1
  return 0
}

/** Hyprland command that removes a desktop (workspace-desktops.lua), or "" if the id is invalid. */
function removeDesktopCommand(workspaceId) {
  if (!(workspaceId > 0)) return ""
  return "function() omarchy_spaces_desktop_remove(" + Math.floor(workspaceId) + ") end"
}

/** Window address as Hyprland expects it ("0x" and hexadecimal), or "" if invalid. */
function windowAddress(address) {
  const hex = String(address || "").replace(/^0x/, "")
  return /^[0-9a-f]+$/i.test(hex) ? "0x" + hex : ""
}

/**
 * Hyprland (Lua) command that sends a window to another desktop without
 * following it, or "" if the data is invalid.
 */
function moveWindowCommand(address, workspaceId) {
  const target = windowAddress(address)
  if (!target || !(workspaceId > 0)) return ""
  return 'hl.dsp.window.move({ workspace = "' + Math.floor(workspaceId) + '", follow = false, window = "address:' + target + '" })'
}

/** Hyprland (Lua) command that shows a desktop, or "" if the id is invalid. */
function focusWorkspaceCommand(workspaceId) {
  if (!(workspaceId > 0)) return ""
  return 'hl.dsp.focus({ workspace = "' + Math.floor(workspaceId) + '" })'
}

/**
 * Desktop of the bar under the pointer, or 0.
 *
 * @param {{ id: number, x: number, y: number, width: number, height: number }[]} boxes
 *   Position of each desktop on the screen.
 */
function spaceAt(boxes, x, y) {
  for (const box of boxes) {
    if (x >= box.x && x < box.x + box.width && y >= box.y && y < box.y + box.height) return box.id
  }
  return 0
}
