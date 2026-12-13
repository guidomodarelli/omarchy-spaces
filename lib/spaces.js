.pragma library

// Desktops bar of the window picker (workspace-overview.qml), like the one in
// Mission Control: which desktops it shows and the Hyprland commands to go to
// one or send a window to it. It is pure logic, kept apart from the QML so it
// can be tested with node (tests/).

// Desktops per Omarchy monitor: each monitor has a block of ten ids
// (default/hypr/monitor-workspaces.lua).
var slotsPerMonitor = 10
// Desktops a monitor can have when it is the only one, like a Mac: its range
// runs into the next block, which no other monitor uses (hypr/range.lua).
var maxDesktops = 16

/**
 * Keep the shortcut digit visible even on the current desktop.
 * @param {number} slot Position on this monitor, with 0 on the keyboard for slot 10.
 * @param {number} workspaceId Hyprland id of this button.
 * @param {number} activeId Workspace displayed on this monitor.
 * @returns {{label: string, current: boolean}} Label and highlight state.
 */
function barIndicator(slot, workspaceId, activeId) {
  return { label: slot === slotsPerMonitor ? "0" : String(slot), current: workspaceId === activeId }
}

/**
 * Desktops a monitor can have: maxDesktops with a single monitor, Omarchy's
 * ten with several, since the next block belongs to another monitor.
 *
 * @param {number} monitorCount Monitors connected (mirrors excluded).
 */
function desktopCapacity(monitorCount) {
  return monitorCount > 1 ? slotsPerMonitor : Math.max(maxDesktops, slotsPerMonitor)
}

/**
 * Workspace lists can retain old entries after a desktop changes id.
 * @param {Array} windows Global Hyprland toplevels in display order.
 * @param {number} workspaceId Desktop to display.
 * @returns {Array} Windows currently assigned to that desktop.
 */
function windowsForWorkspace(windows, workspaceId) {
  return windows.filter(window => window.workspace?.id === workspaceId)
}

/** First id of the Omarchy block that holds a desktop. */
function blockFirst(workspaceId) {
  return Math.floor((workspaceId - 1) / slotsPerMonitor) * slotsPerMonitor + 1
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
 * @param {number} [capacity] Desktops the monitor can have (desktopCapacity);
 *   Omarchy's ten when not given.
 * @param {number} [monitorBlock] Block Omarchy assigned to the monitor (0 for
 *   1-10, 1 for 11-20; see monitorBlocks). Its range starts there, like in
 *   hypr/range.lua. Unknown (undefined or negative), it is the block of the
 *   monitor's lowest desktop.
 * @returns {{ id: number, slot: number, isNew: boolean, current: boolean }[]}
 *   Its own desktops in order, the "+", and then any visiting desktops (from
 *   another monitor's block), numbered within their own block.
 */
function spacesFor(workspaces, monitorName, currentId, capacity, monitorBlock) {
  const ids = []
  for (const workspace of workspaces) {
    if (!workspace || !(workspace.id > 0) || workspace.monitor !== monitorName) continue
    if (!ids.includes(workspace.id)) ids.push(workspace.id)
  }
  if (currentId > 0 && !ids.includes(currentId)) ids.push(currentId)
  ids.sort((left, right) => left - right)

  // The range starts at the monitor's own block, not at a visiting desktop
  // with a lower number; with a single monitor it runs into the next block.
  const first = monitorBlock >= 0
    ? Math.floor(monitorBlock) * slotsPerMonitor + 1
    : blockFirst(ids.length ? ids[0] : Math.max(1, currentId))
  const last = first + Math.max(1, Math.floor(capacity) || slotsPerMonitor) - 1
  const own = ids.filter(id => id >= first && id <= last)
  const visitors = ids.filter(id => id < first || id > last)
  const spaces = own.map(id => ({ id: id, slot: id - first + 1, isNew: false, current: id === currentId }))
  const visiting = visitors.map(id => ({ id: id, slot: (id - 1) % slotsPerMonitor + 1, isNew: false, current: id === currentId }))
  let next = own.length ? own[own.length - 1] + 1 : first
  if (next > last) {
    next = 0
    for (let id = first; id <= last; id++) {
      if (!own.includes(id)) {
        next = id
        break
      }
    }
  }
  if (next) spaces.push({ id: next, slot: next - first + 1, isNew: true, current: false })
  return spaces.concat(visiting)
}

/** IDs navegables en la barra, en el orden de Mission Control y sin el botón «+». */
function barWorkspaceIds(workspaces, monitorName, currentId, capacity, monitorBlock) {
  return spacesFor(workspaces, monitorName, currentId, capacity, monitorBlock)
    .filter(space => !space.isNew).map(space => space.id)
}

/**
 * Block of each monitor (connector -> block) from Omarchy's state file
 * (~/.local/state/omarchy/monitors/workspaces: block, tab, connector, tab,
 * identity per line). A monitor unplugged has no connector and is skipped.
 */
function monitorBlocks(text) {
  const blocks = {}
  for (const line of String(text || "").split("\n")) {
    const fields = line.split("\t")
    if (fields.length >= 3 && fields[1] !== "" && /^\d+$/.test(fields[0])) blocks[fields[1]] = parseInt(fields[0], 10)
  }
  return blocks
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

/**
 * Hyprland (Lua) command that closes a window, like Super + W but without
 * focusing it first, or "" if the address is invalid. The app can still ask
 * before closing (unsaved changes), so the window may stay open.
 */
function closeWindowCommand(address) {
  const target = windowAddress(address)
  if (!target) return ""
  return 'hl.dsp.window.close({ window = "address:' + target + '" })'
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

/**
 * Whether a point is over the spaces bar, gaps between spaces included: the
 * dragged window shrinks once on entering the bar and keeps that size while it
 * crosses from one space to another, instead of growing back in each gap.
 *
 * @param {{ x: number, y: number, width: number, height: number }[]} boxes
 *   Place of each bar space.
 * @param {number} x Point, in the same coordinates as the boxes.
 * @param {number} y
 * @returns {boolean} False with no spaces.
 */
function overSpacesBar(boxes, x, y) {
  if (!boxes.length) return false
  const left = Math.min(...boxes.map(box => box.x))
  const right = Math.max(...boxes.map(box => box.x + box.width))
  const top = Math.min(...boxes.map(box => box.y))
  const bottom = Math.max(...boxes.map(box => box.y + box.height))
  return x >= left && x < right && y >= top && y < bottom
}

/**
 * Width of each desktop in the bar so that all of them fit on the screen, like
 * Mission Control: at its preferred size while there is room, smaller as
 * desktops are added. Whole pixels, so the bar snapshot is drawn as sharp as
 * the bar.
 *
 * @param {number} count Items in the bar (the desktops and the "+").
 * @param {number} available Width the bar can use.
 * @param {number} spacing Gap between two items.
 * @param {number} preferredWidth Width when there is room for all of them.
 * @returns {number} Width of each item, at least 1.
 */
function fittedItemWidth(count, available, spacing, preferredWidth) {
  const items = Math.max(1, Math.floor(count) || 1)
  const fitting = (available - spacing * (items - 1)) / items
  return Math.max(1, Math.floor(Math.min(preferredWidth, fitting)))
}
