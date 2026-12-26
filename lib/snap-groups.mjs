/** Normaliza las direcciones de Lua y de Quickshell antes de compararlas. */
export function addressOf(window) {
  const address = String(window?.address || "").replace(/^0x/, "")
  return /^[0-9a-f]+$/i.test(address) ? address : ""
}

/**
 * La ventana elegida ya fue validada por Hyprland. Su escritorio se actualiza
 * en vivo, pero lastIpcObject puede describirla antes de desfijar o mostrarla.
 */
export function inRegularWorkspace(window) {
  return window?.workspace?.id > 0
}

function availableOn(window, workspaceId) {
  return inRegularWorkspace(window) && window.workspace.id === workspaceId && !window.lastIpcObject?.hidden
    && window.lastIpcObject?.mapped !== false && !window.lastIpcObject?.pinned
}

/** Lista estable de ventanas del escritorio, con la última utilizada primero. */
export function candidates(windows, workspaceId, occupied) {
  return windows.filter(window => availableOn(window, workspaceId) && addressOf(window)
    && !occupied.some(member => member.address === addressOf(window)))
    .sort((first, second) => (first.lastIpcObject?.focusHistoryID ?? Infinity) - (second.lastIpcObject?.focusHistoryID ?? Infinity))
}

/**
 * Una ventana pertenece a un grupo por vez. Conservar los demás miembros de
 * un grupo incompleto si todavía hay al menos dos que se pueden recuperar.
 * @param {Array} groups Grupos activos en la sesión.
 * @param {Array} addresses Ventanas retiradas o movidas.
 * @returns {Array} Grupos que todavía se pueden mostrar.
 */
export function withoutWindows(groups, addresses) {
  const result = []
  for (const group of groups) {
    const members = group.members.filter(member => !addresses.includes(member.address))
    if (members.length > 1) result.push(members.length === group.members.length ? group : Object.assign({}, group, { members }))
  }
  return result
}

/** Solo se publica el grupo después de confirmar una segunda ventana. */
export function remember(groups, group) {
  const others = withoutWindows(groups, group.members.map(member => member.address))
  return group.members.length > 1 ? [group, ...others] : others
}

/** Al sacar una ventana a mano se rompe la distribución completa. */
export function detach(groups, address) {
  const kept = groups.filter(group => !group.members.some(member => member.address === address))
  return kept.length === groups.length ? groups : kept
}

/** Identidades que Hyprland debe vigilar, sin títulos ni geometría de otras ventanas. */
export function watchCommand(groups) {
  const entries = []
  const owners = []
  for (const group of groups) {
    for (const member of group.members) {
      if (!/^[0-9a-f]+$/i.test(member.address)) return ""
      entries.push('"0x' + member.address + '"')
      owners.push('["0x' + member.address + '"]="0x' + group.members[0].address + '"')
    }
  }
  return 'function() if omarchy_spaces_snap_watch then omarchy_spaces_snap_watch({' + entries.join(",") + '},{' + owners.join(",") + '}) end end'
}

/** Excluye direcciones recicladas y ventanas que se movieron a otro escritorio. */
export function visibleGroups(groups, windows, workspaceId) {
  const result = []
  for (const group of groups) {
    if (group.workspaceId && group.workspaceId !== workspaceId) continue
    const members = []
    for (const member of group.members) {
      const window = windows.find(candidate => availableOn(candidate, workspaceId) && addressOf(candidate) === member.address
        && (!member.stable || member.stable === String(candidate.lastIpcObject?.stableId ?? "")))
      if (window) members.push(Object.assign({}, member, { window }))
    }
    if (members.length > 1) result.push(Object.assign({}, group, { members }))
  }
  return result
}

/**
 * Construye una sola operación para el compositor sin interpolar títulos,
 * etiquetas del usuario ni texto libre en la función Lua.
 * @param {number} request Identificador de esta confirmación.
 * @param {number} workspaceId Escritorio que debe seguir activo.
 * @param {Array} items Ventanas con coordenadas globales en píxeles lógicos.
 * @param {boolean} [dropped] Solo una suelta puede cruzar el límite entre monitores.
 * @param {"place"|"activate"|"resize"|"adopt"} [action] Solo colocar puede incluir una ventana nueva.
 * @returns {string} Acción vacía si la solicitud está incompleta.
 */
export function placementCommand(request, workspaceId, items, dropped = false, action = "place") {
  if (![request, workspaceId].every(value => Number.isSafeInteger(value) && value > 0) || !items.length) return ""
  if (dropped && items.length !== 1) return ""
  if (!["place", "activate", "resize", "adopt"].includes(action) || (action !== "place" && items.length < 2)) return ""
  const entries = []
  for (const item of items) {
    if (!/^[0-9a-f]+$/i.test(item.address) || (item.stable && !/^[0-9a-f]+$/i.test(item.stable))
        || ![item.x, item.y, item.width, item.height].every(Number.isSafeInteger)
        || item.width <= 0 || item.height <= 0) return ""
    const identity = item.stable ? ',stable="' + item.stable + '"' : ""
    entries.push('{address="0x' + item.address + '"' + identity + ',x=' + item.x + ',y=' + item.y
      + ',width=' + item.width + ',height=' + item.height + '}')
  }
  return 'function() omarchy_spaces_snap_apply(' + request + ',' + workspaceId + ',{' + entries.join(',') + '},'
    + (dropped ? 'true' : 'false') + ',"' + action + '") end'
}
