import QtQuick
import Quickshell
import "Plugin" as Plugin
import "Plugin/lib/snap-layouts.mjs" as Layouts

// La sesión aislada usa un compositor Wayland sin Hyprland para controlar
// cuándo llega cada confirmación, incluso después de cancelar o vencer.
ShellRoot {
  id: test
  Plugin.Spaces { id: app }
  readonly property var snap: app.children.find(child => child instanceof Plugin.SnapSession)
  readonly property var overview: app.children.find(child => child instanceof Plugin.Overview)
  readonly property var slide: app.children.find(child => child instanceof Plugin.Slide)
  readonly property var changes: [{ address: "abc", index: 0 }]
  property var focused: []
  property double expired: 0

  function expect(condition, message) {
    if (!condition) throw new Error(message)
  }

  function toggleGrid(serial) {
    overview.handleGesture(serial, serial, 1, false, "grid", [])
    overview.handleGesture(serial + 1, serial, 1, true, "grid", [])
  }

  function requestRestore() {
    const group = { layout: snap.available[0], members: changes.concat([{ address: "def", index: 1 }]) }
    snap.restore(group, overview.targetScreen, 1)
    expect(overview.groupPending, "No se envió la restauración del grupo")
    return snap.pending.sequence
  }

  function submit() {
    snap.submit(snap.available[0], changes, changes, false)
    expect(!!snap.pending, "Falta la solicitud de ubicación")
    return snap.pending.sequence
  }

  function run() {
    snap.targetScreen = Quickshell.screens[0]
    snap.workspaceId = 1
    snap.notice(["snap", "area", snap.targetScreen.name, 0, 0, 1600, 960, 10, 10, 10, 10, 5, 5, 5, 5, 2])
    // Dos grupos que se asientan en el mismo cuadro se confirman por separado,
    // aunque las respuestas del compositor lleguen en el orden inverso.
    const area = snap.areas[snap.targetScreen.name]
    const design = snap.available[0]
    const groupFor = (prefix, workspace) => ({ layout: design, workspaceId: workspace, screen: snap.targetScreen.name, area,
      panes: design.zones.map(tile => Layouts.zoneBounds(area, tile)),
      members: [0, 1].map(index => ({ address: prefix + index, index, stable: "" })) })
    snap.groups = [groupFor("a", 1), groupFor("b", 2)]
    const corner = Layouts.insetBox(area, Layouts.zoneBounds(area, Layouts.zone(0, 0, 60, 60)))
    snap.adjusted("a0", corner.x, corner.y, corner.width, corner.height)
    const firstAdoption = snap.sequence
    snap.adjusted("b0", corner.x, corner.y, corner.width, corner.height)
    const secondAdoption = snap.sequence
    expect(firstAdoption !== secondAdoption && snap.adjustments.length === 2, "Una adopción pisó a la otra")
    snap.confirmed(secondAdoption, true)
    snap.confirmed(firstAdoption, true)
    expect(snap.groups.length === 2 && snap.groups.every(group => group.layout.zones.length === 3)
      && !snap.adjustments.length, "Una adopción confirmada no actualizó su grupo")
    snap.groups = []

    snap.focusRequested.connect(address => focused.push(address))
    snap.notice(["snap", "reset", "0xabc"])
    overview.open(true)
    snap.openPicker()
    snap.notice(["snap", "key", "0xabc", snap.targetScreen.name, "start", "full"])
    expect(snap.showingPicker, "Soltar Super al final de un ajuste viejo cerró el selector nuevo")
    expect(!snap.observingClicks, "El selector dejó pasar el clic sin observador")
    snap.drag("watch")
    expect(snap.observingClicks, "El observador activo no pudo iniciar un arrastre")
    snap.cancel()

    snap.mode = "drag"
    snap.address = "abc"
    snap.drag("drop", "abc", 800, 2)
    expect(snap.mode === "picker" && snap.dropped, "El selector perdió el origen del arrastre")
    const cancelled = submit()
    expect(!snap.dropped, "La siguiente ventana heredó un traslado anterior")
    snap.cancel()
    const current = submit()
    snap.confirmed(cancelled, true)
    expect(!focused.length && snap.pending?.sequence === current, "Una respuesta vieja reemplazó el pedido actual")
    snap.confirmed(current, true)
    snap.confirmed(current, true)
    expect(focused.length === 1 && focused[0] === "abc", "El foco debe confirmarse una sola vez")

    const interrupted = submit()
    slide.active = true
    snap.confirmed(interrupted, true)
    expect(!snap.pending && focused.length === 1, "La ubicación interrumpió el cambio de escritorio")
    slide.interrupt()

    expired = submit()
    afterTimeout.start()
  }

  Timer {
    id: afterTimeout
    interval: 1400
    onTriggered: {
      test.expect(!snap.pending, "El pedido no venció al faltar la respuesta del compositor")
      snap.confirmed(test.expired, true)
      const superseded = test.submit()
      overview.open(true)
      snap.confirmed(superseded, true)
      test.expect(overview.handlesSwitches && !snap.pending && focused.length === 1, "La grilla perdió el foco")
      overview.reveal = 1
      overview.dismiss()
      const request = test.requestRestore()
      overview.open(true)
      snap.confirmed(request, true)
      afterReopen.start()
    }
  }

  Timer {
    id: afterReopen
    interval: 1400
    onTriggered: {
      test.expect(overview.handlesSwitches && !snap.pending && focused.length === 1, "El cierre anterior cambió el foco")
      snap.openPicker()
      test.expect(snap.showingPicker && !overview.opened, "Mission Control siguió abierto sobre el selector")
      overview.toggleMissionControl()
      test.expect(overview.handlesSwitches && !snap.active, "La grilla no recuperó el control")
      snap.openPicker()
      test.expect(snap.showingPicker && !overview.opened && !overview.closing, "La entrada de la grilla tapó el selector")
      afterInterruption.start()
    }
  }

  Timer {
    id: afterInterruption
    interval: 600
    onTriggered: {
      test.expect(snap.showingPicker && !overview.opened && overview.reveal === 0 && focused.length === 1,
        "La animación interrumpida volvió a dibujar la grilla o cambió el foco")
      test.toggleGrid(1)
      test.expect(overview.handlesSwitches && overview.ownsKeyboard && !snap.active,
        "Super + Tab no recuperó el teclado del selector")
      const request = test.requestRestore()
      test.toggleGrid(3)
      snap.confirmed(request, true)
      test.expect(!snap.pending && overview.handlesSwitches && overview.ownsKeyboard,
        "Super + Tab cerró la grilla al interrumpir la restauración de un grupo")
      overview.reveal = 1
      test.toggleGrid(5)
      test.expect(!overview.handlesSwitches, "El segundo atajo no cerró la grilla vacía")
      test.toggleGrid(7)
      test.expect(overview.handlesSwitches, "El tercer atajo no interrumpió el cierre")
      // Una confirmación tardía del cierre no puede elegir ni cerrar.
      overview.handleGesture(9, 5, 2, true, "grid", [])
      afterGridReopen.start()
    }
  }

  Timer {
    id: afterGridReopen
    interval: 600
    onTriggered: {
      test.expect(overview.handlesSwitches && overview.ownsKeyboard && overview.reveal === 1 && focused.length === 1,
        "El cierre anterior retiró la grilla reabierta o cambió el foco")
      console.log("Interrupciones de Spaces verificadas")
      Qt.quit()
    }
  }

  Component.onCompleted: Qt.callLater(run)
}
