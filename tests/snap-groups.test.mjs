import assert from "node:assert/strict"
import { test } from "node:test"
import { execFileSync } from "node:child_process"
import { candidates, detach, inRegularWorkspace, placementCommand, remember, visibleGroups, watchCommand, withoutWindows } from "../lib/snap-groups.mjs"

const item = { address: "5627fea21cc0", stable: "1800000b", x: 807, y: 12, width: 781, height: 936 }

test("el selector usa el escritorio actual aunque la última consulta sea anterior a desfijar la ventana", () => {
  const workspace = { id: 1 }
  assert.equal(inRegularWorkspace({ workspace }), true)
  assert.equal(inRegularWorkspace({ workspace, lastIpcObject: { pinned: true } }), true)
  assert.equal(inRegularWorkspace({ workspace, lastIpcObject: { hidden: true } }), true)
  for (const window of [undefined, {}, { workspace: { name: "special:scratchpad" } }, { workspace: { id: -99 } }])
    assert.equal(inRegularWorkspace(window), false)
})

test("Super + Z admite identificadores hexadecimales que incluyen letras", () => {
  const command = placementCommand(25, 1, [item])
  // El contrato público es una función Lua. Comprobar los argumentos que
  // recibe el extremo del compositor, incluso cuando el id contiene letras.
  const output = execFileSync("lua", ["-"], {
    input: `function omarchy_spaces_snap_apply(request, workspace, items)
      local entry = items[1]
      print(request, workspace, #items, entry.address, entry.stable, entry.x, entry.y, entry.width, entry.height)
    end
    (${command})()`,
    encoding: "utf8"
  })
  assert.deepEqual(output.trim().split("\t"), ["25", "1", "1", "0x5627fea21cc0", "1800000b", "807", "12", "781", "936"])
})

test("solo una suelta individual permite cruzar al escritorio visible de otro monitor", () => {
  for (const dropped of [true, false]) {
    const command = placementCommand(26, 11, [item], dropped)
    const result = execFileSync("lua", ["-"], {
      input: `function omarchy_spaces_snap_apply(request, workspace, items, dropped)
        print(workspace, #items, dropped)
      end
      (${command})()`, encoding: "utf8"
    })
    assert.deepEqual(result.trim().split("\t"), ["11", "1", String(dropped)])
  }
  assert.equal(placementCommand(26, 11, [item, { ...item, address: "23" }], true), "")
})

function windowFor(address, focusHistoryID, metadata = {}, workspace = 1) {
  return { address: "0x" + address, workspace: { id: workspace },
    lastIpcObject: { focusHistoryID, stableId: "1800000" + address, ...metadata } }
}

const members = ["a", "b", "c", "d"].map((address, index) => ({ address, index, stable: "1800000" + address }))

test("las sugerencias siguen el orden de uso sin repetir ni incluir escritorios ajenos", () => {
  const windows = [windowFor("a", 0), windowFor("b", 3), windowFor("c", 2), windowFor("d", 1, {}, 2),
    windowFor("e", 5, { pinned: true }), windowFor("f", 4, { hidden: true }), windowFor("22", 6, { mapped: false })]
  assert.deepEqual(candidates(windows, 1, [members[0]]), [windows[2], windows[1]])
  assert.deepEqual(candidates(windows, 1, members), [])
})

test("el grupo se publica al confirmar la segunda ventana y se conserva al cerrar una de tres", () => {
  const first = { members: members.slice(0, 1) }
  const pair = { members: members.slice(0, 2) }
  const triple = { members: members.slice(0, 3) }
  assert.deepEqual(remember([], first), [])
  const initial = remember([], pair)
  assert.deepEqual(initial, [pair])
  const extended = remember(initial, triple)
  assert.deepEqual(extended, [triple])
  assert.deepEqual(withoutWindows(extended, ["c"]), [pair])
  assert.deepEqual(withoutWindows(initial, ["b"]), [])
  assert.deepEqual(remember(extended, { members: members.slice(2) }), [{ members: members.slice(2) }, pair])
  assert.equal(extended[0].members.length, 3)
})

test("Super + Tab excluye de un grupo las ventanas cerradas, ocultas, desplazadas o recicladas", () => {
  const groups = [{ members: members.slice(0, 3) }]
  const active = [windowFor("a", 1), windowFor("c", 0)]
  for (const removed of [[], [windowFor("b", 2, {}, 2)], [windowFor("b", 2, { hidden: true })],
    [windowFor("b", 2, { pinned: true })], [windowFor("b", 2, { mapped: false })],
    [windowFor("b", 2, { stableId: "1800001b" })]]) {
    const windows = active.concat(removed)
    const shown = visibleGroups(groups, windows, 1)
    assert.equal(shown.length, 1)
    assert.deepEqual(shown[0].members.map(member => member.window), active)
    assert.deepEqual(visibleGroups(groups, windows, 2), [])
    assert.deepEqual(visibleGroups(groups, windows.slice(1), 1), [])
  }
})

test("Una identidad inválida impide enviar el lote completo al compositor", () => {
  for (const invalid of [{ address: "0x23" }, { stable: '18");end' }, { y: NaN }, { width: -1 }])
    assert.equal(placementCommand(25, 1, [item, { ...item, ...invalid }]), "")
})

test("mover una ventana rompe el grupo entero, sin afectar otra distribución", () => {
  const first = { members: members.slice(0, 3), workspaceId: 1 }
  const second = { members: [{ address: "4" }, { address: "5" }], workspaceId: 2 }
  const groups = [first, second]
  assert.equal(detach(groups, "ff"), groups)
  assert.deepEqual(detach(groups, "a"), [second])
  assert.deepEqual(visibleGroups([first], [windowFor("a", 1, {}, 2), windowFor("b", 0, {}, 2)], 2), [])
  assert.equal(groups.length, 2)
})

test("la vigilancia se apaga sin grupos y rechaza direcciones ajenas al protocolo", () => {
  for (const group of [[], [{ members: [{ address: "01b" }, { address: "c" }] }]]) {
    const output = execFileSync("lua", ["-"], {
      input: `function omarchy_spaces_snap_watch(addresses) print(table.concat(addresses, ",")) end
        (${watchCommand(group)})()`, encoding: "utf8"
    })
    assert.equal(output.trim(), group.length ? "0x01b,0xc" : "")
  }
  assert.equal(watchCommand([{ members: [{ address: '42");' }] }]), "")
  assert.equal(placementCommand(22, 1, [item], false, "activate"), "")
  assert.equal(placementCommand(22, 1, [item, item], false, 'resize"'), "")
})

test("el compositor distingue grupos superpuestos que comparten escritorio", () => {
  const groups = [{ members: members.slice(0, 2) }, { members: members.slice(2) }]
  const output = execFileSync("lua", ["-"], {
    input: `function omarchy_spaces_snap_watch(addresses, owners)
      for _, address in ipairs(addresses) do print(address, owners[address]) end
    end
    (${watchCommand(groups)})()`, encoding: "utf8"
  })
  assert.deepEqual(output.trim().split("\n"), ["0xa\t0xa", "0xb\t0xa", "0xc\t0xc", "0xd\t0xc"])
})
