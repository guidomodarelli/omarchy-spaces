import { presets, units, validZones, zone, zoneBounds } from "./snap-layouts.mjs"
import { resizedPanes } from "./snap-dividers.mjs"

// Píxeles lógicos que puede quedar corrido un borde soltado a mano. Las zonas
// válidas más cercanas están a un sexto de la pantalla, así que no hay ambigüedad.
export const adoptTolerance = 40
// Al encoger una ventana también vale cortar su zona por la mitad o en tercios.
const splitUnits = [units / 3, units / 2, 2 * units / 3]

function intersection(first, second) {
  const x = Math.max(first.x, second.x)
  const y = Math.max(first.y, second.y)
  const width = Math.min(first.x + first.width, second.x + second.width) - x
  const height = Math.min(first.y + first.height, second.y + second.height) - y
  return width > 0 && height > 0 ? { x, y, width, height } : null
}

function same(first, second) {
  return first.x === second.x && first.y === second.y && first.width === second.width && first.height === second.height
}

// Lo que queda de una zona al quitarle otra solo sirve como hueco si sigue
// siendo un rectángulo. Una L o una zona partida en dos no forma un diseño.
function remainder(pane, covered) {
  const common = intersection(pane, covered)
  if (!common) return pane
  if (same(common, pane)) return null
  const spansX = common.x === pane.x && common.width === pane.width
  const spansY = common.y === pane.y && common.height === pane.height
  if (spansX && common.y === pane.y) return { x: pane.x, y: common.y + common.height, width: pane.width, height: pane.height - common.height }
  if (spansX && common.y + common.height === pane.y + pane.height) return { x: pane.x, y: pane.y, width: pane.width, height: common.y - pane.y }
  if (spansY && common.x === pane.x) return { x: common.x + common.width, y: pane.y, width: pane.width - common.width, height: pane.height }
  if (spansY && common.x + common.width === pane.x + pane.width) return { x: pane.x, y: pane.y, width: common.x - pane.x, height: pane.height }
  return undefined
}

// Posición de un borde en unidades del diseño según la geometría actual.
function proportionalUnit(area, axis, pixel) {
  const start = axis === "x" ? area.x + area.outer.left : area.y + area.outer.top
  const inner = axis === "x" ? area.width - area.outer.left - area.outer.right : area.height - area.outer.top - area.outer.bottom
  return Math.min(units - 1, Math.max(1, Math.round((pixel - start) * units / inner)))
}

// Cada borde de una zona en píxeles corresponde a un borde del diseño. Dos
// separadores independientes pueden terminar en el mismo píxel con unidades
// distintas: ahí manda la geometría actual, que es la que ve el usuario.
function edgeUnits(area, panes, zones, axis) {
  const size = axis === "x" ? "width" : "height"
  const result = new Map()
  const conflicts = new Set()
  for (const [index, pane] of panes.entries()) {
    const tile = zones[index]
    for (const [pixel, unit] of [[pane[axis], tile[axis]], [pane[axis] + pane[size], tile[axis] + tile[size]]]) {
      if (result.has(pixel) && result.get(pixel) !== unit) conflicts.add(pixel)
      else result.set(pixel, unit)
    }
  }
  for (const pixel of conflicts) result.set(pixel, proportionalUnit(area, axis, pixel))
  return result
}

// Suma las divisiones comunes que el diseño todavía no tiene, en la misma
// posición en la que zoneBounds las ubicaría para un diseño nuevo.
function withSplits(area, edges, axis) {
  const taken = new Set(edges.values())
  for (const unit of splitUnits) {
    const bounds = zoneBounds(area, axis === "x" ? zone(unit, 0, units - unit) : zone(0, unit, units, units - unit))
    const pixel = bounds[axis]
    if (!taken.has(unit) && !edges.has(pixel)) edges.set(pixel, unit)
  }
  return edges
}

// Busca el borde de zona cuyo marco con márgenes queda más cerca del borde visible.
function snapEdge(value, edges, inset, tolerance) {
  let best = null
  for (const edge of edges) {
    const distance = Math.abs(value - inset(edge))
    if (distance <= tolerance && (!best || distance < best.distance)) best = { edge, distance }
  }
  return best?.edge ?? null
}

function snappedPane(area, box, xEdges, yEdges, tolerance) {
  const right = area.x + area.width
  const bottom = area.y + area.height
  const left = snapEdge(box.x, xEdges, edge => edge + (edge > area.x ? area.inner : area.outer).left + area.border, tolerance)
  const top = snapEdge(box.y, yEdges, edge => edge + (edge > area.y ? area.inner : area.outer).top + area.border, tolerance)
  const end = snapEdge(box.x + box.width, xEdges, edge => edge - (edge < right ? area.inner : area.outer).right - area.border, tolerance)
  const foot = snapEdge(box.y + box.height, yEdges, edge => edge - (edge < bottom ? area.inner : area.outer).bottom - area.border, tolerance)
  if ([left, top, end, foot].includes(null) || end <= left || foot <= top) return null
  return { x: left, y: top, width: end - left, height: foot - top }
}

function designFor(zones) {
  const key = tile => [tile.x, tile.y, tile.width, tile.height].join(",")
  const shape = zones.map(key).sort().join(" ")
  const preset = presets.find(candidate => candidate.zones.length === zones.length
    && candidate.zones.map(key).sort().join(" ") === shape)
  return { id: preset ? preset.id : "adjusted", zones }
}

/**
 * Reinterpreta el grupo cuando una de sus ventanas se estiró, encogió o movió
 * a mano. Si sus bordes quedaron cerca de bordes de zona, el grupo conserva a
 * todas las ventanas con un diseño nuevo que cubre el monitor una sola vez.
 * @param {object} group Grupo con área, diseño, zonas en píxeles y miembros.
 * @param {string} address Ventana ajustada, sin el prefijo 0x.
 * @param {{x:number,y:number,width:number,height:number}} box Marco visible en coordenadas locales.
 * @param {number} [tolerance] Distancia máxima entre cada borde y su zona.
 * @returns {object|null} Grupo con el nuevo reparto, o null si la forma no encaja o no cambió de zonas.
 */
export function adoptedGroup(group, address, box, tolerance = adoptTolerance) {
  const member = group?.members.find(candidate => candidate.address === address)
  const zones = group?.layout?.zones
  if (!member || !zones || zones.length !== group.panes.length) return null
  const xUnits = edgeUnits(group.area, group.panes, zones, "x")
  const yUnits = edgeUnits(group.area, group.panes, zones, "y")
  withSplits(group.area, xUnits, "x")
  withSplits(group.area, yUnits, "y")
  const pane = snappedPane(group.area, box, [...xUnits.keys()], [...yUnits.keys()], tolerance)
  if (!pane) return null
  // Volver a la misma zona es un retoque manual, no un diseño nuevo: como
  // cualquier ajuste independiente, saca a la ventana del grupo.
  const original = group.panes[member.index]
  if (same(pane, original)) return null
  const occupied = new Set(group.members.map(candidate => candidate.index))
  const kept = []
  for (const [index, other] of group.panes.entries()) {
    if (index === member.index) {
      kept.push({ index, pane })
      continue
    }
    const common = intersection(pane, other)
    if (!common) kept.push({ index, pane: other })
    else if (occupied.has(index) || !same(common, other)) return null
  }
  const freed = remainder(original, pane)
  if (freed === undefined) return null
  if (freed) kept.push({ index: -1, pane: freed })
  const panes = kept.map(entry => entry.pane)
  const unitsOf = item => ({ x: xUnits.get(item.x), y: yUnits.get(item.y),
    width: xUnits.get(item.x + item.width) - xUnits.get(item.x), height: yUnits.get(item.y + item.height) - yUnits.get(item.y) })
  const design = designFor(panes.map(unitsOf))
  if (!validZones(design.zones)) return null
  const members = group.members.map(candidate => Object.assign({}, candidate,
    { index: kept.findIndex(entry => entry.index === candidate.index) }))
  return Object.assign({}, group, { layout: design, panes, members })
}

/**
 * Vuelve a poner un separador donde lo ubica el diseño del grupo. Mueve solo
 * ese borde, con las zonas que están unidas a él, como un arrastre exacto.
 * @param {object} group Grupo con área, diseño y zonas en píxeles.
 * @param {object} divider Separador de dividersFor.
 * @returns {Array} Zonas en píxeles; las mismas si ya estaba en su lugar.
 */
export function restoredPanes(group, divider) {
  const tile = group.layout?.zones[divider.indices[0]]
  if (!tile) return group.panes
  const bounds = zoneBounds(group.area, tile)
  const target = divider.axis === "x" ? bounds.x + bounds.width : bounds.y + bounds.height
  return resizedPanes(group, divider, target - divider.boundary)
}
