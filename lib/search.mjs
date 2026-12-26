import { list, normalize } from "./applications.mjs"

// Solo accesos que abren otra vista. Las acciones de sesión con efectos
// inmediatos o que requieren confirmación quedan en Inicio.
const actions = [
  ["settings", "ajustes settings"], ["appearance", "tema fondo wallpaper theme"],
  ["capture", "captura screenshot"], ["clipboard", "copiar pegar clipboard"],
  ["keys", "atajos teclas keyboard"], ["overview", "ventanas mission control"],
  ["snap", "distribuciones snap"], ["monitor", "procesos activity"],
  ["network", "wifi internet ethernet"], ["audio", "volumen sonido micrófono"],
  ["bluetooth", "auriculares bluetooth"]
]
const folders = ["documents", "downloads", "pictures"]
const maxMatches = 12

/** Crea el índice en memoria al abrir. Una aplicación puede tener un nombre
 * traducido, el original de su entrada XDG y palabras clave del paquete. */
export function catalog(entries, windows, label) {
  const rows = []
  function append(item, aliases) {
    rows.push({ item, name: normalize(item.name), aliases: normalize(aliases) })
  }
  for (const { entry, name, category } of list(entries, "", label)) {
    append({ kind: "app", name, entry },
      [entry.name, entry.id, entry.genericName, category, ...(entry.keywords || [])].join(" "))
  }
  for (const window of windows) {
    if (!window.title || !(window.workspace?.id > 0) || !window.address) continue
    append({ kind: "window", name: window.title, address: window.address }, window.lastIpcObject?.class || "")
  }
  for (const [key, keywords] of actions) append({ kind: "action", key, name: label(key) }, keywords)
  for (const key of folders) append({ kind: "folder", key, name: label(key) }, key)
  return rows
}

function score(row, query, terms) {
  if (row.name === query) return 0
  if (row.name.startsWith(query)) return 1
  if (row.name.includes(" " + query)) return 2
  if (row.name.includes(query)) return 3
  if (query.length < 2) return -1
  if (terms.every(term => row.name.includes(term) || row.aliases.includes(term))) return 4
  // Abreviaturas como "clc" para Calculadora, por debajo de todas las
  // coincidencias literales y solo en nombres cortos de aplicaciones.
  if (row.item.kind !== "app" || terms.length > 1 || query.length < 3 || query[0] !== row.name[0]) return -1
  let offset = 0
  for (const character of query) {
    offset = row.name.indexOf(character, offset) + 1
    if (!offset) return -1
  }
  return 5
}

/** Ordena primero por grado de coincidencia. Los empates conservan el orden del catálogo. */
export function find(rows, input) {
  const query = normalize(input.trim())
  if (!query) return []
  const terms = query.split(/\s+/)
  return rows.map(row => ({ item: row.item, rank: score(row, query, terms) }))
    .filter(match => match.rank >= 0)
    .sort((first, second) => first.rank - second.rank)
    .slice(0, maxMatches).map(match => match.item)
}

/** La posición cambia al cerrarse una ventana o llegar archivos. El destino no. */
export function identity(result) {
  return result.kind + ":" + (result.address ?? result.entry?.id ?? result.key ?? result.url ?? result.name)
}
