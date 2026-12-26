// Mitades y cuadrantes deben coincidir con hypr/window-geometry.lua. Probar ambos en tests/snap-geometry.test.mjs.
// Una misma cuadrícula expresa mitades, tercios, cuartos y proporciones
// personalizadas sin redondear hasta conocer la pantalla de destino.
export const units = 120
export const minSpan = 20
export const maxZones = 8
export const maxSavedLayouts = 6
export const maxNameLength = 32
const half = units / 2
const third = units / 3
const edgeDistance = 16
const cornerSpan = 0.16
const panelSpan = 0.42

export function zone(x = 0, y = 0, width = units, height = units) {
  return { x, y, width, height }
}

export const presets = [
  { id: "halves", zones: [zone(0, 0, half), zone(half, 0, half)] },
  { id: "wide", zones: [zone(0, 0, 2 * third), zone(2 * third, 0, third)] },
  { id: "columns", zones: [zone(0, 0, third), zone(third, 0, third), zone(2 * third, 0, third)] },
  { id: "main", zones: [zone(0, 0, half), zone(half, 0, half, half), zone(half, half, half, half)] },
  { id: "quarters", zones: [zone(0, 0, half, half), zone(half, 0, half, half),
    zone(0, half, half, half), zone(half, half, half, half)] },
  { id: "rows", zones: [zone(0, 0, units, half), zone(0, half, units, half)] }
]

/**
 * Identifica el diseño y la zona de un atajo. El orden de las zonas también
 * indica qué hueco se sugiere a continuación.
 * @param {string} horizontal Lado horizontal, o full.
 * @param {string} vertical Lado vertical, o full.
 * @returns {{layout: object, index: number}|null} Posición ocupada.
 */
export function fromSides(horizontal, vertical) {
  const column = ["start", "end"].indexOf(horizontal)
  const row = ["start", "end"].indexOf(vertical)
  if (column < 0 && row < 0) return null
  const id = column < 0 ? "rows" : row < 0 ? "halves" : "quarters"
  return { layout: presets.find(layout => layout.id === id),
    index: column < 0 ? row : row < 0 ? column : 2 * row + column }
}

/**
 * La barra de escritorio forma parte del borde. En cada esquina basta con
 * alcanzar uno de los dos bordes para evitar tener que apuntar al último píxel.
 * @param {number} x Coordenada local en el monitor.
 * @param {number} y Coordenada local en el monitor.
 * @param {object} area Rectángulo utilizable, sin paneles.
 * @returns {object|null} Apertura del selector, una zona, o movimiento libre.
 */
export function edgeTarget(x, y, area) {
  const localX = x - area.x
  const localY = y - area.y
  const nearX = Math.min(localX, area.width - localX) <= edgeDistance
  const nearY = Math.min(localY, area.height - localY) <= edgeDistance
  if (!nearX && !nearY) return null
  const center = area.width / 2
  if (nearY && localY < area.height / 2 && Math.abs(localX - center) <= center * panelSpan)
    return { picker: true }
  const side = (position, span) => position < span * cornerSpan ? "start"
    : position > span * (1 - cornerSpan) ? "end" : "full"
  return fromSides(side(localX, area.width), side(localY, area.height))
}

/**
 * Rectángulo del fondo de una zona, hasta el centro del espacio entre
 * ventanas y hasta los extremos del monitor útil en los bordes exteriores.
 * @param {object} area Área local después de reservar los paneles.
 * @param {object} tile Zona relativa del diseño.
 * @returns {{x:number,y:number,width:number,height:number}} Límites sin solapar zonas.
 */
export function zoneBounds(area, tile) {
  const boundary = (span, before, after, offset) => offset === 0 ? 0 : offset === units ? span
    : before + Math.floor((span - before - after) * offset / units)
  const horizontal = offset => area.x + boundary(area.width, area.outer.left, area.outer.right, offset)
  const vertical = offset => area.y + boundary(area.height, area.outer.top, area.outer.bottom, offset)
  const x = horizontal(tile.x)
  const y = vertical(tile.y)
  return { x, y, width: horizontal(tile.x + tile.width) - x, height: vertical(tile.y + tile.height) - y }
}

/**
 * Convierte límites compartidos a píxeles lógicos. Vista previa y envío a
 * Hyprland comparten este resultado, con el borde dentro de la zona.
 * @param {object} area Área local con márgenes y el mayor grosor entre el borde normal y el activo, calculado en Lua.
 * @param {object} tile Zona relativa del diseño.
 * @returns {{x:number,y:number,width:number,height:number}} Caja con el título.
 */
export function boxFor(area, tile) {
  return insetBox(area, zoneBounds(area, tile))
}

/** Descuenta bordes y márgenes de una zona en píxeles, también al deslizar el separador. */
export function insetBox(area, bounds) {
  const left = (bounds.x > area.x ? area.inner : area.outer).left + area.border
  const top = (bounds.y > area.y ? area.inner : area.outer).top + area.border
  const right = (bounds.x + bounds.width < area.x + area.width ? area.inner : area.outer).right + area.border
  const bottom = (bounds.y + bounds.height < area.y + area.height ? area.inner : area.outer).bottom + area.border
  return { x: bounds.x + left, y: bounds.y + top,
    width: Math.max(1, bounds.width - left - right), height: Math.max(1, bounds.height - top - bottom) }
}

/** Devuelve el nuevo diseño sin tocar el borrador anterior, que sirve para deshacer. */
export function divide(zones, index, axis, ratio = 0.5) {
  const tile = zones[index]
  const size = axis === "x" ? "width" : "height"
  if (!tile || tile[size] < minSpan * 2 || zones.length >= maxZones) return zones
  const span = Math.min(tile[size] - minSpan, Math.max(minSpan, Math.round(tile[size] * ratio)))
  const first = Object.assign({}, tile, { [size]: span })
  const second = Object.assign({}, tile, { [axis]: tile[axis] + span, [size]: tile[size] - span })
  return zones.slice(0, index).concat([first, second], zones.slice(index + 1))
}

/**
 * Mueve los dos lados de un divisor de manera solidaria sin crear huecos.
 * @param {Array} zones Diseño al pulsar el divisor.
 * @param {"x"|"y"} axis Eje perpendicular al divisor.
 * @param {number} boundary Posición inicial en la cuadrícula.
 * @param {number} to Nueva posición en la cuadrícula.
 * @returns {Array} Zonas ajustadas a la dimensión mínima.
 */
export function moveDivider(zones, axis, boundary, to) {
  if (boundary <= 0 || boundary >= units) return zones
  const moved = shiftBoundary(zones, axis, boundary, to, minSpan)
  return validZones(moved) ? moved : zones
}

/**
 * Aplica un único desplazamiento a las dos caras de una división. El editor
 * usa su cuadrícula completa y un grupo usa píxeles y solo los lados unidos.
 * @param {Array} zones Rectángulos antes del gesto.
 * @param {"x"|"y"} axis Eje a modificar.
 * @param {number} boundary Coordenada compartida original.
 * @param {number} to Coordenada deseada en las mismas unidades.
 * @param {number} minimum Tamaño mínimo de cada rectángulo.
 * @param {number[]} [indices] Rectángulos unidos por este separador.
 * @returns {Array} Nuevo reparto sin modificar la entrada.
 */
export function shiftBoundary(zones, axis, boundary, to, minimum, indices) {
  const size = axis === "x" ? "width" : "height"
  let change = Math.round(to) - boundary
  const affected = indices ?? zones.map((tile, index) => index)
  for (const index of affected) {
    const tile = zones[index]
    const available = Math.max(0, tile[size] - minimum)
    if (tile[axis] === boundary) change = Math.min(change, available)
    if (tile[axis] + tile[size] === boundary) change = Math.max(change, -available)
  }
  if (!change) return zones
  return zones.map((tile, index) => {
    if (!affected.includes(index)) return tile
    if (tile[axis] === boundary) return Object.assign({}, tile, { [axis]: boundary + change, [size]: tile[size] - change })
    if (tile[axis] + tile[size] === boundary) return Object.assign({}, tile, { [size]: tile[size] + change })
    return tile
  })
}

function intersects(first, second) {
  return first.x < second.x + second.width && second.x < first.x + first.width
    && first.y < second.y + second.height && second.y < first.y + first.height
}

/** Un diseño válido cubre el monitor entero exactamente una vez. */
export function validZones(zones) {
  return Array.isArray(zones) && zones.length >= 2 && zones.length <= maxZones
    && zones.every((tile, index) => tile && [tile.x, tile.y, tile.width, tile.height].every(Number.isInteger)
      && tile.x >= 0 && tile.y >= 0 && tile.width >= minSpan && tile.height >= minSpan
      && tile.width + tile.x <= units && tile.height + tile.y <= units
      && !zones.slice(0, index).some(other => intersects(tile, other)))
    && zones.reduce((area, tile) => area + tile.width * tile.height, 0) === units * units
}

/**
 * Devuelve null ante datos inválidos para conservar el archivo original.
 * @param {object} value Documento de diseños locales ya decodificado.
 * @returns {Array|null} Diseños sin campos ejecutables ni identificadores externos.
 */
export function readLayouts(value) {
  if (!value || value.version !== 1 || !Array.isArray(value.layouts) || value.layouts.length > maxSavedLayouts) return null
  const result = []
  for (const layout of value.layouts) {
    if (!layout || typeof layout.name !== "string" || !layout.name.trim() || layout.name.length > maxNameLength
      || result.some(other => other.name === layout.name.trim()) || !validZones(layout.zones)) return null
    result.push({ name: layout.name.trim(), zones: layout.zones.map(tile => zone(tile.x, tile.y, tile.width, tile.height)) })
  }
  return result
}
