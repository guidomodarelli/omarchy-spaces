import assert from "node:assert/strict"
import { test } from "node:test"
import { catalog, find, identity } from "../lib/search.mjs"
import { calculate } from "../lib/calculator.mjs"

const label = key => ({ omacalc: "Calculadora", pictures: "Imágenes", clipboard: "Portapapeles" })[key] || key
const rows = catalog([
  { id: "calendar", name: "Calendario", keywords: ["citas"] },
  { id: "omacalc", name: "Calculator" },
  { id: "cal", name: "Cal" },
  { id: "news", name: "Noticias locales" },
  { id: "secret", name: "Secreto", noDisplay: true }
], [
  { title: "Notas de viaje", address: "abc", workspace: { id: 3 } },
  { title: "Notas minimizadas", address: "def", workspace: { id: -1 } }
], label)

test("Primero el nombre exacto, después prefijos e interior del nombre", () => {
  assert.deepEqual(find(rows, " Cal ").map(row => row.name),
    ["Cal", "Calculadora", "Calendario", "Noticias locales"])
  assert.deepEqual(find(rows, "  "), [])
  assert.deepEqual(find(rows, "secreto"), [])
})

test("Acepta nombres alternativos, palabras clave, acentos y abreviaturas", () => {
  for (const term of ["calculator", "cálculadora", "clcd"]) {
    assert.equal(find(rows, term)[0].entry.id, "omacalc")
  }
  assert.equal(find(rows, "citas")[0].name, "Calendario")
  assert.equal(find(rows, "imagenes")[0].key, "pictures")
  assert.equal(find(rows, "pegar")[0].key, "clipboard")
  assert.equal(find(rows, "wifi")[0].key, "network")
})

test("Las ventanas se identifican por dirección y el texto libre nunca se ejecuta", () => {
  assert.deepEqual(find(rows, "viaje notas"), [{ kind: "window", name: "Notas de viaje", address: "abc" }])
  for (const term of ["minimizadas", "shutdown", "reboot", "logout", "touch /tmp/foo"]) {
    assert.deepEqual(find(rows, term), [])
  }
})

test("Operaciones locales con precedencia, paréntesis, decimales y signo", () => {
  assert.equal(calculate("1+2×3"), 7)
  assert.equal(calculate("-(2 + 1) ÷ 2"), -1.5)
  assert.equal(calculate("0,1 + 0.2"), 0.3)
  assert.equal(calculate("3 - 3"), 0)
  assert.equal(calculate("10.1-10"), 0.1)
  assert.equal(calculate("1000.1-1000"), 0.1)
  assert.equal(calculate("1000000000000.5+1"), 1000000000001.5)
  assert.equal(calculate("1/3*3"), 1)
  assert.equal(calculate("0.14*100"), 14)
  assert.equal(calculate("1500-75"), 1425)
  assert.equal(calculate("1000-10"), 990)
  assert.equal(calculate("12345678901234+1"), 12345678901235)
  assert.equal(calculate("99999999999999-1"), 99999999999998)
})

test("La calculadora descarta texto, código, consultas parciales y división por cero", () => {
  for (const term of ["", "-5", "8/0", "1/(1/0)", "1/0*0", "9007199254740992+1", "2..2+3", "(4+2", "5*2)", "5 *", "1+2;foo()", "4 2+1", "2+".repeat(60)]) {
    assert.equal(calculate(term), null)
  }
})

test("Las fechas y los códigos no se ofrecen como restas", () => {
  for (const query of ["2024-01-15", "2026-01", "0800-555"]) assert.equal(calculate(query), null)
  assert.equal(calculate("2026 - 01"), 2025)
})

test("La identidad distingue ventanas con el mismo nombre aunque se cierre una", () => {
  const windows = ["aa", "bb", "cc"].map(address => ({ title: "Notas", address, workspace: { id: 1 } }))
  const before = find(catalog([], windows, label), "notas")
  const after = find(catalog([], windows.slice(1), label), "notas")
  const selected = identity(before[1])
  assert.equal(after.find(item => identity(item) === selected).address, "bb")
  assert.notEqual(identity(after[1]), selected)
})
