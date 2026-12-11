// Verifica el lugar de cada tarjeta en la grilla del selector de ventanas
// (lib/layout.js).
// Correr con: node --test tests/layout.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/layout.js", import.meta.url)

/** Carga el módulo como QML: `.pragma library` es de QML y node no la entiende. */
function loadLayout() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const layout = loadLayout()
const space = { availableWidth: 1792, availableHeight: 700, gap: 24, labelHeight: 30, maximumCardWidth: 640, screenWidth: 1920, screenHeight: 1080 }
const area = { panelWidth: 1920, top: 300, availableHeight: 700, gap: 24, labelHeight: 30 }

function slots(count) {
  const size = layout.gridSize(count, space)
  return Array.from({ length: count }, (_, position) => layout.cardSlot(position, count, size, area))
}

test("elige las columnas que dejan las tarjetas más grandes, sin pasar del máximo", () => {
  assert.equal(layout.gridSize(1, space).columns, 1)
  assert.equal(layout.gridSize(1, space).width, 640)
  const four = layout.gridSize(4, space)
  assert.equal(four.columns, 2)
  assert.ok(Math.abs(four.height - four.width * 1080 / 1920) < 1e-9, "La tarjeta conserva la proporción del monitor")
})

test("con el mismo tamaño posible, las ventanas van lado a lado", () => {
  // Con dos ventanas, una o dos columnas llegan al máximo de 640: gana dos.
  const two = layout.gridSize(2, space)
  assert.equal(two.columns, 2)
  assert.equal(two.width, 640)
  const placed = slots(2)
  assert.equal(placed[0].y, placed[1].y, "Las dos en la misma fila")
})

test("una fila incompleta queda centrada, como en la Mac", () => {
  const three = slots(3)
  const size = layout.gridSize(3, space)
  if (size.columns === 2) {
    const center = three[2].x + three[2].width / 2
    assert.ok(Math.abs(center - 960) <= 1, "La tarjeta sola de la última fila va al centro: " + center)
  }
  const one = slots(1)[0]
  assert.ok(Math.abs(one.x + one.width / 2 - 960) <= 1, "Una sola tarjeta va al centro")
})

test("las tarjetas no se pisan y el bloque entra en el alto libre", () => {
  for (const count of [2, 3, 5, 7]) {
    const placed = slots(count)
    for (let first = 0; first < placed.length; first++) {
      for (let second = first + 1; second < placed.length; second++) {
        const a = placed[first]
        const b = placed[second]
        const apart = a.x + a.width <= b.x || b.x + b.width <= a.x || a.y + a.height <= b.y || b.y + b.height <= a.y
        assert.ok(apart, `Con ${count} tarjetas, la ${first} y la ${second} se pisan`)
      }
    }
    const bottom = Math.max(...placed.map(slot => slot.y + slot.height))
    assert.ok(bottom <= area.top + area.availableHeight + 1, `Con ${count} tarjetas el bloque se pasa del alto libre`)
  }
})

test("las que están afuera no ocupan lugar y las demás corren", () => {
  const windows = ["a", "b", "c", "d"]
  assert.deepEqual([...layout.slotPositions(windows, [])], [0, 1, 2, 3])
  assert.deepEqual([...layout.slotPositions(windows, ["a"])], [-1, 0, 1, 2], "Sin la primera")
  assert.deepEqual([...layout.slotPositions(windows, ["c"])], [0, 1, -1, 2], "Sin una del medio")
  assert.deepEqual([...layout.slotPositions(windows, ["d"])], [0, 1, 2, -1], "Sin la última")
  assert.deepEqual([...layout.slotPositions(windows, ["b", "d"])], [0, -1, 1, -1], "Sin dos")
})

test("la tarjeta que sale se desvanece hacia donde se cierra el hueco", () => {
  assert.equal(layout.exitDirection(0, 3), 1, "La primera, hacia la derecha")
  assert.equal(layout.exitDirection(2, 3), -1, "La última, hacia la izquierda")
  assert.equal(layout.exitDirection(1, 3), 0, "Una del medio, hacia adentro")
  assert.equal(layout.exitDirection(0, 1), 0, "La única, hacia adentro")
})
