/** Identificadores en el orden en que se muestran en Inicio. */
const favoriteIds = ["omarchy-browser", "folio", "omawrite", "omacalc"]

const groups = [
  ["internet", ["Network", "WebBrowser", "Email", "Chat", "InstantMessaging"]],
  ["office", ["Office", "WordProcessor", "Calendar", "Education", "Science"]],
  ["media", ["Graphics", "AudioVideo", "Video", "Audio", "Photography"]],
  ["games", ["Game"]],
  ["assistants", []],
  ["tools", ["Utility", "FileManager", "Calculator", "TextEditor"]],
  ["development", ["Development", "IDE"]],
  ["system", ["Settings", "System"]]
]

/** Algunas aplicaciones web no declaran ninguna categoría XDG. */
function groupIndex(entry) {
  const tags = entry.categories || []
  const name = entry.name.toLowerCase()
  if (/^(chatgpt|claude|gemini|agent|codex|copilot)$/.test(name)) return groups.findIndex(([key]) => key === "assistants")
  if (/^(basecamp|notion|google docs|google drive)$/.test(name)) return groups.findIndex(([key]) => key === "office")
  if (/^(whatsapp|telegram|discord|gmail|slack|signal)$/.test(name)) return 0
  const index = groups.findIndex(([, categories]) => categories.some(tag => tags.includes(tag)))
  return index === -1 ? groups.length : index
}

/** Normaliza nombres y búsquedas de Inicio y del panel de búsqueda. */
export function normalize(value) {
  return value.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
}

/**
 * Copia los datos del catálogo al abrir un panel. Al reindexar, Quickshell
 * destruye las entradas anteriores aunque la misma aplicación siga instalada.
 * @param {Array} entries Entradas XDG de Quickshell.
 * @returns {Array} Datos independientes de los objetos de escritorio.
 */
export function snapshot(entries) {
  return entries.map(entry => ({
    id: entry.id, icon: entry.icon, name: entry.name, noDisplay: entry.noDisplay, genericName: entry.genericName,
    categories: Array.from(entry.categories || []), keywords: Array.from(entry.keywords || []),
    execString: entry.execString, workingDirectory: entry.workingDirectory, runInTerminal: entry.runInTerminal
  }))
}

/**
 * Conserva el orden de Inicio cuando falta alguna aplicación.
 * @param {Array} entries Catálogo de la apertura actual.
 * @returns {Array} Accesos disponibles en este equipo.
 */
export function favorites(entries) {
  return favoriteIds.map(id => entries.find(entry => entry.id === id)).filter(Boolean)
}

/** Un único destino por aplicación. Al buscar, la lista vuelve a ser alfabética. */
export function list(entries, query, label) {
  const term = normalize(query.trim())
  const rows = []
  for (const entry of entries) {
    if (entry.noDisplay || !entry.name) continue
    const index = groupIndex(entry)
    const category = label(groups[index]?.[0] || "other")
    const name = favoriteIds.includes(entry.id) ? label(entry.id) : entry.name
    if (term && !normalize([entry.id, entry.name, name, category].join(" ")).includes(term)) continue
    rows.push({entry, name, category, index})
  }
  rows.sort((first, second) => (term ? 0 : first.index - second.index) || first.name.localeCompare(second.name))
  for (let i = 0; i < rows.length; i++) {
    rows[i].heading = !term && (!i || rows[i - 1].index !== rows[i].index) ? rows[i].category : ""
  }
  return rows
}
