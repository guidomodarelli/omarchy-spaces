import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts
import "lib/snap-groups.mjs" as Groups
import "lib/snap-adjust.mjs" as Adjust

Item {
  id: root

  property string mode: "idle"
  property var targetScreen: null
  property var areas: ({})
  readonly property var area: areas[targetScreen?.name ?? ""] ?? null
  property string address: ""
  property int workspaceId: 0
  property var choice: null
  property bool draggingPicker: false
  property bool fromPicker: false
  property bool dropped: false
  property var layout: null
  property int zoneIndex: -1
  property var occupied: []
  property var groups: []
  readonly property string watched: Groups.watchCommand(groups)
  onWatchedChanged: if (watched) Hyprland.dispatch(watched)
  property var pending: null
  // Adopciones enviadas y todavía sin confirmar, una por pedido. Dos grupos
  // pueden asentarse en el mismo cuadro y confirmarse en cualquier orden.
  property var adjustments: []
  // Ventana que el usuario está redimensionando con el ratón. Su forma
  // intermedia no cuenta: el grupo decide recién al soltar.
  property string resizing: ""
  property string pendingShortcutAddress: ""
  property double sequence: 0
  property int editing: -1
  property bool observingClicks: false
  property bool suspendDividers: false
  readonly property var windows: Hyprland.toplevels.values
  readonly property var candidates: mode === "assist" ? Groups.candidates(windows, workspaceId, occupied) : []
  readonly property bool interactive: mode === "picker" || mode === "assist" || mode === "edit"
  readonly property bool showingPicker: mode === "picker" || (mode === "drag" && draggingPicker)
  readonly property bool active: interactive || (mode === "drag" && (draggingPicker || !!choice))
  readonly property var preview: choice && area ? Layouts.boxFor(area, choice.layout.zones[choice.index]) : null
  readonly property var available: Layouts.presets.concat(store.saved)
  readonly property alias storage: store
  // Pasar el puntero por otro monitor no debe cerrar el editor ni el selector.
  readonly property int activeWorkspace: targetScreen ? Hyprland.monitorFor(targetScreen)?.activeWorkspace?.id ?? 0 : 0
  signal focusRequested(string address)
  signal groupActivated(var members)

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }
  function translate(key) { return strings.t(key) }
  function title(design) { return design.name || translate("snap." + design.id) }

  SnapLayouts {
    id: store
    onCommitted: index => {
      if (root.mode !== "edit") return
      root.mode = "picker"
      root.choice = index >= 0 ? { layout: root.available[Layouts.presets.length + index], index: 0 } : null
    }
  }

  SnapOverlay {
    id: overlay
    session: root
  }

  SnapDividers {
    id: dividers
    session: root
    suspended: root.suspendDividers || root.mode !== "idle" || !!root.pending
  }

  function cancel() {
    confirmation.stop()
    retryActivation.stop()
    pending = null
    pendingShortcutAddress = ""
    mode = "idle"
    choice = null
    draggingPicker = false
    fromPicker = false
    dropped = false
    occupied = []
    address = ""
    layout = null
  }

  function findWindow(id) {
    return windows.find(window => Groups.addressOf(window) === id)
  }

  function start(id, screen) {
    if (!screen || !areas[screen.name] || !Groups.inRegularWorkspace(findWindow(id))) return false
    const workspace = Hyprland.monitorFor(screen)?.activeWorkspace?.id ?? 0
    if (workspace <= 0) return false
    targetScreen = screen
    workspaceId = workspace
    address = id
    Hyprland.refreshToplevels()
    return true
  }

  function showEditor(index) {
    if (store.writing || !store.ready) return
    store.issue = ""
    editing = index
    choice = null
    draggingPicker = false
    mode = "edit"
  }

  function openPicker() {
    draggingPicker = false
    choice = null
    mode = "picker"
  }

  // El observador ya verificó que es un traslado real, no una selección de
  // texto, un cambio de tamaño o el arrastre de un archivo.
  function drag(action, id, x, y) {
    if (action === "resize") {
      resizing = id
      return
    }
    if (action === "resized") {
      if (resizing === id) resizing = ""
      if (/^[0-9a-f]+$/i.test(id))
        Hyprland.dispatch("function() if omarchy_spaces_snap_recheck then omarchy_spaces_snap_recheck(\"0x" + id + "\") end end")
      return
    }
    if (action === "watch") {
      if (mode === "picker") observingClicks = true
      return
    }
    if (action === "click") {
      if (targetScreen) overlay.releasedOutside(x - targetScreen.x, y - targetScreen.y)
      return
    }
    if (action === "cancel") {
      if (mode === "drag") cancel()
      return
    }
    if (mode !== "drag" || id !== address) groups = Groups.detach(groups, id)
    const screen = Quickshell.screens.find(monitor => x >= monitor.x && y >= monitor.y
      && x < monitor.x + monitor.width && y < monitor.y + monitor.height)
    if (mode !== "drag" || id !== address || targetScreen !== screen) {
      const keepPicker = mode === "picker" && screen === targetScreen
      cancel()
      if (!start(id, screen)) return
      observingClicks = true
      fromPicker = keepPicker
      draggingPicker = keepPicker
      mode = "drag"
      refreshAreas()
    }
    const localX = x - screen.x
    const localY = y - screen.y
    const edge = Layouts.edgeTarget(localX, localY, area)
    if (edge?.picker) draggingPicker = true
    else if (draggingPicker && !overlay.nearPicker(localX, localY) && (!fromPicker || edge)) draggingPicker = false
    choice = draggingPicker ? overlay.hit(localX, localY) : edge
    if (action !== "drop") return
    // La suelta puede abrir el selector y terminar después con clic o Enter.
    dropped = true
    if (choice) place(choice.layout, choice.index, id)
    else if (draggingPicker && overlay.nearPicker(localX, localY)) openPicker()
    else cancel()
  }

  function keyboard(action, id, monitor, horizontal, vertical) {
    // Hyprland puede restaurar el mapa de teclas antes de avisar que se
    // soltó Super. Si ya se abrió otra vista, su cancelación tiene prioridad.
    if (action === "key" && pendingShortcutAddress !== id) return
    cancel()
    if (!start(id, Quickshell.screens.find(screen => screen.name === monitor))) return
    if (action === "open") openPicker()
    else {
      const selected = Layouts.fromSides(horizontal, vertical)
      if (selected) complete(selected.layout, [member(id, selected.index)])
    }
  }

  function member(id, index) {
    return { address: id, index, stable: String(findWindow(id)?.lastIpcObject?.stableId ?? "") }
  }

  function place(design, index, id) {
    if (pending || !design?.zones[index] || !findWindow(id)) return
    const next = member(id, index)
    const members = mode === "assist" ? occupied.concat([next]) : [next]
    submit(design, members, [next], false)
  }

  function restore(group, screen, workspace) {
    cancel()
    if (group.workspaceId && (group.workspaceId !== workspace || group.screen !== screen?.name)) return
    targetScreen = screen
    workspaceId = workspace
    submit(group.layout, group.members, group.members, true)
  }

  function placement(changes, boxes, screen, workspace, action, drop) {
    const items = changes.map(change => {
      const box = boxes[change.index]
      return Object.assign({}, change, box, { x: box.x + screen.x, y: box.y + screen.y })
    })
    sequence = Math.max(sequence + 1, Date.now())
    return Groups.placementCommand(sequence, workspace, items, drop, action)
  }

  function submit(design, members, changes, restoring) {
    if (!area || !targetScreen) return
    const boxes = design.zones.map(tile => Layouts.boxFor(area, tile))
    const command = placement(changes, boxes, targetScreen, workspaceId, restoring ? "activate" : "place", dropped)
    dropped = false
    if (!command) {
      console.warn("Spaces.snap operación=ubicar motivo=geometría_inválida")
      cancel()
      return
    }
    pending = { sequence, design, members, restoring, command }
    mode = "idle"
    choice = null
    draggingPicker = false
    confirmation.restart()
    Hyprland.dispatch(command)
  }

  // Una ventana del grupo cambió de forma a mano. Si sus bordes encajan en
  // zonas, todo el grupo adopta ese diseño; si no, la ventana sale del grupo.
  function adjusted(id, x, y, width, height) {
    if (id === resizing) return
    const group = groups.find(candidate => candidate.members.some(member => member.address === id))
    const screen = group ? Quickshell.screens.find(monitor => monitor.name === group.screen) : null
    if (!group || !screen) return
    // Si el grupo ya tiene una adopción en vuelo, partir del diseño que pidió.
    const previous = adjustments.filter(operation => operation.root === group).pop()
    const base = previous ? previous.to : group
    const adopted = Adjust.adoptedGroup(base, id, { x: x - screen.x, y: y - screen.y, width, height })
    const boxes = adopted?.panes.map(pane => Layouts.insetBox(adopted.area, pane))
    const command = adopted ? placement(adopted.members, boxes, screen, group.workspaceId, "adopt", false) : ""
    if (!command) {
      adjustments = adjustments.filter(operation => operation.root !== group)
      groups = Groups.detach(groups, id)
      return
    }
    adjustments = adjustments.concat([{ sequence, address: id, root: group, from: base, to: adopted, sent: Date.now() }])
    adjustmentTimeout.start()
    Hyprland.dispatch(command)
  }

  function adjustmentConfirmed(request, accepted) {
    const operation = adjustments.find(candidate => candidate.sequence === request)
    if (!operation) return false
    adjustments = adjustments.filter(candidate => candidate !== operation)
    const current = groups.find(candidate => candidate === operation.from || candidate === operation.root)
    if (!accepted) {
      adjustments = adjustments.filter(candidate => candidate.root !== operation.root)
      groups = Groups.detach(groups, operation.address)
    } else if (current) {
      // Las adopciones siguientes del mismo grupo apuntan al grupo publicado.
      adjustments = adjustments.map(candidate => candidate.root === operation.root
        ? Object.assign({}, candidate, { root: operation.to }) : candidate)
      groups = groups.map(candidate => candidate === current ? operation.to : candidate)
    }
    return true
  }

  Timer {
    id: adjustmentTimeout
    interval: 300
    repeat: true
    onTriggered: {
      const now = Date.now()
      for (const operation of root.adjustments.filter(candidate => now - candidate.sent > 1200)) {
        console.warn("Spaces.snap operación=adoptar dependencia=Hyprland motivo=sin_confirmación solicitud=" + operation.sequence)
        root.adjustments = root.adjustments.filter(candidate => candidate.root !== operation.root)
        root.groups = Groups.detach(root.groups, operation.address)
      }
      if (!root.adjustments.length) stop()
    }
  }

  // Solo una confirmación del compositor incorpora ventanas a un grupo.
  function confirmed(request, accepted) {
    if (dividers.confirmed(request, accepted) || adjustmentConfirmed(request, accepted)) return
    if (!pending || request !== pending.sequence) return
    const operation = pending
    pending = null
    confirmation.stop()
    if (!accepted) {
      cancel()
      return
    }
    const last = operation.members[operation.members.length - 1]
    if (operation.restoring) {
      cancel()
      groupActivated(operation.members)
    } else {
      complete(operation.design, operation.members)
      if (mode === "idle") focusRequested(last.address)
    }
  }

  function complete(design, members) {
    const panes = design.zones.map(tile => Layouts.zoneBounds(area, tile))
    groups = Groups.remember(groups, { layout: design, members, workspaceId, screen: targetScreen.name, area, panes })
    const next = design.zones.findIndex((tile, index) => !members.some(item => item.index === index))
    if (next < 0 || !Groups.candidates(windows, workspaceId, members).length) {
      cancel()
      return
    }
    occupied = members
    layout = design
    zoneIndex = next
    choice = { layout: design, index: next }
    mode = "assist"
  }

  function groupsFor(windows, workspace) {
    return Groups.visibleGroups(groups, windows, workspace)
  }

  // Solo se reintenta cuando el compositor aún tiene el teclado de la
  // grilla. El vencimiento y la cancelación pertenecen a la solicitud original.
  Timer {
    id: retryActivation
    interval: 16
    onTriggered: if (root.pending?.restoring) Hyprland.dispatch(root.pending.command)
  }

  Timer {
    id: confirmation
    interval: 1200
    onTriggered: {
      if (!root.pending) return
      console.warn("Spaces.snap operación=ubicar dependencia=Hyprland motivo=sin_confirmación solicitud=" + root.pending.sequence)
      root.cancel()
    }
  }

  function refreshAreas() {
    Hyprland.dispatch("function() if omarchy_spaces_snap_metrics then omarchy_spaces_snap_metrics() end end")
  }
  // En un inicio en frío aún no llega el primer evento de Hyprland. Esperar
  // al monitor evita perder las métricas del primer arrastre tras iniciar sesión.
  Component.onCompleted: if (Hyprland.focusedMonitor) refreshAreas()

  function notice(parts) {
    const action = parts[1]
    if (action === "covers") {
      // El compositor identifica al grupo por su primer miembro, como watchCommand.
      dividers.foregroundGroupId = parts.length === 3 ? Groups.addressOf({ address: parts[2] }) : ""
    } else if (action === "area") {
      const values = parts.slice(3).map(Number)
      const sides = offset => ({ left: values[offset], top: values[offset + 1], right: values[offset + 2], bottom: values[offset + 3] })
      areas = Object.assign({}, areas, { [parts[2]]: { x: values[0], y: values[1], width: values[2], height: values[3],
        outer: sides(4), inner: sides(8), border: values[12] } })
    } else if (action === "detached") groups = Groups.detach(groups, parts[2].replace(/^0x/, ""))
    else if (action === "adjusted") {
      const values = parts.slice(3).map(Number)
      if (values.length === 4 && values.every(Number.isSafeInteger)) adjusted(parts[2].replace(/^0x/, ""), ...values)
      else groups = Groups.detach(groups, parts[2].replace(/^0x/, ""))
    }
    else if (action === "waiting") {
      if (pending?.restoring && pending.sequence === Number(parts[2])) retryActivation.restart()
    } else if (action === "applied" || action === "rejected") confirmed(Number(parts[2]), action === "applied")
    else if (action === "reset") {
      cancel()
      pendingShortcutAddress = parts[2].replace(/^0x/, "")
      groups = Groups.detach(groups, pendingShortcutAddress)
    } else if (action === "open" || action === "key") {
      if (action === "open") observingClicks = false
      keyboard(action, parts[2].replace(/^0x/, ""), parts[3], parts[4], parts[5])
    }
  }

  onActiveWorkspaceChanged: if (mode !== "drag" && workspaceId !== activeWorkspace) cancel()
  onCandidatesChanged: if (mode === "assist" && !candidates.length) cancel()

  Connections {
    target: Hyprland
    function onFocusedMonitorChanged() {
      if (Hyprland.focusedMonitor) root.refreshAreas()
    }
    function onRawEvent(event) {
      if (event.name === "omarchy-spaces-drag") {
        const fields = String(event.data).split(" ")
        root.drag(fields[0], fields[1], Number(fields[2]), Number(fields[3]))
      } else if (event.name === "custom") {
        const data = String(event.data)
        if (data.startsWith("omarchy-spaces-snap ")) root.notice(data.split(" "))
        else if (data.startsWith("omarchy-spaces-switcher ")) root.cancel()
      } else if (event.name === "pin") {
        Hyprland.refreshToplevels()
      } else if (event.name === "closewindow") {
        const id = String(event.data).replace(/^0x/, "")
        root.groups = Groups.withoutWindows(root.groups, [id])
        if (root.address === id || root.occupied.some(member => member.address === id)) root.cancel()
      } else if (event.name === "configreloaded" || event.name === "monitoradded" || event.name === "monitorremoved") {
        root.cancel()
        if (event.name === "configreloaded") {
          dividers.foregroundGroupId = ""
          root.groups = []
        }
        root.refreshAreas()
      }
    }
  }
}
