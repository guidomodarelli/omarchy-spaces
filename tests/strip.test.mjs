// Verifica a qué lugar de la tira de workspace-swipe.qml va un atajo repetido
// mientras la tira se desliza (lib/strip.js).
// Correr con: node --test tests/strip.test.mjs
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { test } from "node:test"
import vm from "node:vm"

const modulePath = new URL("../lib/strip.js", import.meta.url)

/**
 * Carga el módulo como lo hace QML: `.pragma library` es una directiva de QML
 * que el motor de node no entiende, así que se quita antes de evaluarlo.
 */
function loadStrip() {
  const source = readFileSync(modulePath, "utf8").replace(/^\.pragma library\s*$/m, "")
  const context = vm.createContext({})
  vm.runInContext(source, context, { filename: modulePath.pathname })
  return context
}

const { extendTarget } = loadStrip()

/**
 * Arma una tira: currentId en el lugar 0 (la captura) y los demás lugares.
 * Devuelve lo que necesita extendTarget y la tira, para seguir encadenando.
 */
function strip(currentId, desktops) {
  const places = new Map([[0, currentId], ...Object.entries(desktops).map(([position, id]) => [Number(position), id])])
  return {
    places,
    workspaceAt: position => places.get(position) ?? 0,
    positions: () => [...places.keys()],
  }
}

/** Aplica un destino nuevo a la tira como lo hace extend() del QML. */
function extend(state, targetIndex, committedId, destinationId) {
  const target = extendTarget(state.workspaceAt, state.positions(), targetIndex, committedId, destinationId)
  if (target.place) state.places.set(target.index, destinationId)
  return target
}

test("yendo del 2 al 1, el 3 va a la derecha del 2 en lugar de descartarse", () => {
  // Super + 1 desde el 2: la captura del 2 en 0 y el 1 a la izquierda.
  const state = strip(2, { [-1]: 1 })
  const target = extend(state, -1, 1, 3)
  assert.deepEqual({ ...target }, { index: 1, place: true })
  assert.equal(state.workspaceAt(1), 3)
  assert.equal(state.workspaceAt(-1), 1, "El 1 debe quedar donde estaba")
})

test("alternar 1 y 2 rápido y después ir al 3 termina en el 3", () => {
  const state = strip(2, { [-1]: 1 })
  let index = -1
  let committed = 1
  for (const destination of [2, 1, 2, 1, 3]) {
    index = extend(state, index, committed, destination).index
    committed = destination
  }
  assert.equal(state.workspaceAt(index), 3)
  assert.deepEqual([-1, 0, 1].map(state.workspaceAt), [1, 2, 3], "Los escritorios deben quedar en orden")
})

test("volver a un escritorio que ya está en la tira no lo duplica", () => {
  // Super + 2 desde el 1, después 3 y de vuelta 1 (la captura).
  const state = strip(1, { 1: 2, 2: 3 })
  const target = extend(state, 2, 3, 1)
  assert.deepEqual({ ...target }, { index: 0, place: false })
  assert.equal(state.workspaceAt(1), 2, "El 2 no debe pisarse con el 1")
})

test("un destino al lado del actual se pone en el lugar vecino", () => {
  const state = strip(1, { 1: 2 })
  assert.deepEqual({ ...extend(state, 1, 2, 3) }, { index: 2, place: true })
})

test("un destino sin lugar en orden se pone más allá de la captura y nunca encima", () => {
  // Del 3 al 1 y después el 2, que iría entre el 1 y la captura del 3.
  const state = strip(3, { [-1]: 1 })
  const target = extend(state, -1, 1, 2)
  assert.notEqual(target.index, 0)
  assert.equal(state.workspaceAt(target.index), 2)
  assert.equal(state.workspaceAt(0), 3, "La captura no se cambia")
})

test("un escritorio más allá del destino se reemplaza por el destino", () => {
  // Del 1 al 5 (lugar 1) y después al 7 (lugar 2), y de vuelta al 6.
  const state = strip(1, { 1: 5, 2: 7 })
  const target = extend(state, 2, 7, 6)
  // El 5 no está entre el 7 y el 6: su lugar, el vecino del 7, pasa a ser del 6.
  assert.deepEqual({ ...target }, { index: 1, place: true })
  assert.equal(state.workspaceAt(1), 6)
})
