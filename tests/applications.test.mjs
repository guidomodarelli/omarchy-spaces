import assert from "node:assert/strict"
import { test } from "node:test"
import { list } from "../lib/applications.mjs"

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
