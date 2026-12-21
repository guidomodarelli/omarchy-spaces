import assert from "node:assert/strict"
import { test } from "node:test"
import { execFileSync } from "node:child_process"
import { inRegularWorkspace, placementCommand } from "../lib/snap-groups.mjs"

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

test("Una identidad inválida impide enviar el lote completo al compositor", () => {
  for (const invalid of [{ address: "0x23" }, { stable: '18");end' }, { y: NaN }, { width: -1 }])
    assert.equal(placementCommand(25, 1, [item, { ...item, ...invalid }]), "")
})
