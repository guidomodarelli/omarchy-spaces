// Mitades y cuadrantes deben coincidir con hypr/window-geometry.lua. Probar ambos en tests/snap-geometry.test.mjs.
// Una misma cuadrícula expresa mitades, tercios, cuartos y proporciones
// personalizadas sin redondear hasta conocer la pantalla de destino.
export const units = 120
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
 * Convierte límites compartidos a píxeles lógicos. Vista previa y envío a
 * Hyprland comparten este resultado, con el borde dentro de la zona.
 * @param {object} area Área local con márgenes exteriores e interiores.
 * @param {object} tile Zona relativa del diseño.
 * @returns {{x:number,y:number,width:number,height:number}} Caja con el título.
 */
export function boxFor(area, tile) {
  const outer = area.outer
  const inner = area.inner
  const width = area.width - outer.left - outer.right
  const height = area.height - outer.top - outer.bottom
  const right = tile.x + tile.width
  const bottom = tile.y + tile.height
  const leftEdge = Math.floor(width * tile.x / units) + (tile.x ? inner.left : 0) + area.border
  const topEdge = Math.floor(height * tile.y / units) + (tile.y ? inner.top : 0) + area.border
  const rightEdge = Math.floor(width * right / units) - (right < units ? inner.right : 0) - area.border
  const bottomEdge = Math.floor(height * bottom / units) - (bottom < units ? inner.bottom : 0) - area.border
  return { x: area.x + outer.left + leftEdge, y: area.y + outer.top + topEdge,
    width: Math.max(1, rightEdge - leftEdge), height: Math.max(1, bottomEdge - topEdge) }
}
