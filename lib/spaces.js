.pragma library

// Barra de escritorios del selector de ventanas (workspace-overview.qml), como
// la de Mission Control: qué escritorios muestra y los comandos de Hyprland
// para ir a uno o mandarle una ventana. Es lógica pura, aparte del QML, para
// poder probarla con node (tests/).

// Escritorios por monitor de Omarchy: cada monitor tiene un bloque de diez ids
// (default/hypr/monitor-workspaces.lua).
var slotsPerMonitor = 10

/** Lugar (1-10) de un escritorio dentro del bloque de su monitor. */
function slotOf(workspaceId) {
  return (workspaceId - 1) % slotsPerMonitor + 1
}

/**
 * Escritorios del monitor, en orden, y al final el lugar del próximo que se
 * agregue con el "+" (isNew), como en la Mac: después del último, o en el
 * primer hueco si el bloque está lleno hasta el final. Es el mismo que elige
 * workspace-desktops.lua. Sin lugar libre no hay escritorio nuevo.
 *
 * @param {{ id: number, monitor: string }[]} workspaces Escritorios de Hyprland
 *   (los especiales tienen id negativo y se ignoran).
 * @param {string} monitorName Monitor del selector.
 * @param {number} currentId Escritorio que se ve ahora en ese monitor: define
 *   el bloque aunque el monitor todavía no tenga otros.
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

/** Texto Lua seguro para un nombre de monitor. */
function luaString(value) {
  return '"' + String(value || "").replace(/[^A-Za-z0-9_.:-]/g, "") + '"'
}

/**
 * Comando de Hyprland que agrega un escritorio al monitor (workspace-desktops.lua)
 * y, si se da una ventana, la manda ahí sin seguirla.
 */
function addDesktopCommand(monitorName, address) {
  const target = windowAddress(address)
  const move = target
    ? ' if id then hl.dispatch(hl.dsp.window.move({ workspace = tostring(id), follow = false, window = "address:' + target + '" })) end'
    : ""
  return "function() local id = omarchy_spaces_desktop_add(" + luaString(monitorName) + ")" + move + " end"
}

/**
 * Comando de Hyprland que lleva un escritorio al lugar de otro
 * (workspace-desktops.lua), o "" si los ids no sirven o son el mismo.
 */
function moveDesktopCommand(fromId, toId) {
  if (!(fromId > 0) || !(toId > 0) || fromId === toId) return ""
  return "function() omarchy_spaces_desktop_move(" + Math.floor(fromId) + ", " + Math.floor(toId) + ") end"
}

/** Texto Lua entre comillas con cualquier contenido escapado (UTF-8 pasa tal cual). */
function luaQuoted(value) {
  return '"' + String(value ?? "").replace(/[\\"]/g, match => "\\" + match)
    .replace(/[\u0000-\u001f\u007f]/g, character => "\\" + character.charCodeAt(0)) + '"'
}

/**
 * Comando de Hyprland que le pone un nombre a un escritorio
 * (workspace-desktops.lua); vacío vuelve a "Escritorio N".
 */
function renameDesktopCommand(workspaceId, name) {
  if (!(workspaceId > 0)) return ""
  return "function() omarchy_spaces_desktop_rename(" + Math.floor(workspaceId) + ", " + luaQuoted(name) + ") end"
}

/** Nombres del archivo de workspace-desktops.lua (id, tabulación, nombre por línea), por id. */
function parseNames(text) {
  const names = {}
  for (const line of String(text || "").split("\n")) {
    const match = /^(\d+)\t(.+)$/.exec(line)
    if (match) names[Number(match[1])] = match[2]
  }
  return names
}

/**
 * Nombre visible de un escritorio: el propio, o defaultName con su número en
 * %1 ("Desktop %1" en inglés).
 */
function spaceName(space, names, defaultName) {
  if (!space || space.isNew) return "+"
  return (names && names[space.id]) || String(defaultName || "Desktop %1").replace("%1", space.slot)
}

/**
 * Cuánto se corre (en lugares, -1, 0 o 1) el escritorio de la posición index
 * mientras se arrastra el de draggedIndex hasta el lugar de dropIndex: los del
 * medio le abren paso, como en la Mac.
 */
function reorderShift(index, draggedIndex, dropIndex) {
  if (draggedIndex < 0 || dropIndex < 0 || index === draggedIndex) return 0
  if (draggedIndex < dropIndex && index > draggedIndex && index <= dropIndex) return -1
  if (draggedIndex > dropIndex && index >= dropIndex && index < draggedIndex) return 1
  return 0
}

/** Comando de Hyprland que quita un escritorio (workspace-desktops.lua), o "" si el id no sirve. */
function removeDesktopCommand(workspaceId) {
  if (!(workspaceId > 0)) return ""
  return "function() omarchy_spaces_desktop_remove(" + Math.floor(workspaceId) + ") end"
}

/** Dirección de una ventana como la espera Hyprland ("0x" y hexadecimal), o "" si no es válida. */
function windowAddress(address) {
  const hex = String(address || "").replace(/^0x/, "")
  return /^[0-9a-f]+$/i.test(hex) ? "0x" + hex : ""
}

/**
 * Comando de Hyprland (Lua) que manda una ventana a otro escritorio sin
 * seguirla, o "" si los datos no sirven.
 */
function moveWindowCommand(address, workspaceId) {
  const target = windowAddress(address)
  if (!target || !(workspaceId > 0)) return ""
  return 'hl.dsp.window.move({ workspace = "' + Math.floor(workspaceId) + '", follow = false, window = "address:' + target + '" })'
}

/** Comando de Hyprland (Lua) que muestra un escritorio, o "" si el id no sirve. */
function focusWorkspaceCommand(workspaceId) {
  if (!(workspaceId > 0)) return ""
  return 'hl.dsp.focus({ workspace = "' + Math.floor(workspaceId) + '" })'
}

/**
 * Escritorio de la barra sobre el que está el puntero, o 0.
 *
 * @param {{ id: number, x: number, y: number, width: number, height: number }[]} boxes
 *   Lugar de cada escritorio en la pantalla.
 */
function spaceAt(boxes, x, y) {
  for (const box of boxes) {
    if (x >= box.x && x < box.x + box.width && y >= box.y && y < box.y + box.height) return box.id
  }
  return 0
}
