import assert from "node:assert/strict"
import { test } from "node:test"
import { favorites, list, snapshot } from "../lib/applications.mjs"

const entries = [
  {name: "Notas", categories: ["Office", "Utility"]},
  {name: "Browser", id: "omarchy-browser", categories: ["Network"]},
  {name: "ChatGPT"},
  {name: "Oculta", noDisplay: true},
  {name: "Archivos", categories: ["FileManager","System"]},
  {name: "Calendario", categories: ["Office"]},
  {name: "Otra"}
]
const label = key => ({"omarchy-browser": "Navegador", office: "Productividad", assistants: "Asistentes de IA"}[key] || key)

test("Inicio conserva los accesos y los nombres tras reemplazar las entradas XDG", () => {
  const files = { id: "folio", name: "Files", icon: "folder", categories: ["FileManager"], keywords: ["folder"] }
  const catalog = snapshot([{ id: "omacalc", name: "Calculadora" }, files, ...entries])

  files.id = undefined
  files.icon = undefined
  files.keywords.length = 0
  files.categories.length = 0

  const shortcuts = favorites(catalog)
  assert.deepEqual(shortcuts.map(entry => entry.id), ["omarchy-browser", "folio", "omacalc"])
  assert.equal(shortcuts[1].icon, "folder")
  assert.deepEqual(shortcuts[1].keywords, ["folder"])
  assert.deepEqual(shortcuts[1].categories, ["FileManager"])
  assert.equal(list(catalog, "folio", label)[0].entry.id, "folio")
})

test("Cada aplicación visible aparece una vez y solo la primera lleva encabezado", () => {
  const rows = list(entries, "", label)
  assert.deepEqual(rows.map(row => row.heading), ["internet", "Productividad", "", "Asistentes de IA", "tools", "other"])
  assert.deepEqual(rows.map(row => row.name), ["Navegador", "Calendario", "Notas", "ChatGPT", "Archivos", "Otra"])
})

test("La búsqueda global admite categoría, nombre traducido y nombre original", () => {
  assert.deepEqual(list(entries, "productividad", label).map(row => row.name), ["Calendario", "Notas"])
  for (const query of ["Navegador", "browser"]) {
    const [result] = list(entries, query, label)
    assert.equal(result.heading, "")
    assert.equal(result.entry, entries[1])
  }
})
