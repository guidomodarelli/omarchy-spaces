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

/**
 * Construye una sola operación para el compositor sin interpolar títulos,
 * etiquetas del usuario ni texto libre en la función Lua.
 * @param {number} request Identificador de esta confirmación.
 * @param {number} workspaceId Escritorio que debe seguir activo.
 * @param {Array} items Ventanas con coordenadas globales en píxeles lógicos.
 * @param {boolean} [dropped] Solo una suelta puede cruzar el límite entre monitores.
 * @returns {string} Acción vacía si la solicitud está incompleta.
 */
export function placementCommand(request, workspaceId, items, dropped = false) {
  if (![request, workspaceId].every(value => Number.isSafeInteger(value) && value > 0) || !items.length) return ""
  if (dropped && items.length !== 1) return ""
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
    + (dropped ? 'true' : 'false') + ') end'
}
