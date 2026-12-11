import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons as Commons
import "lib/strip.js" as Strip

// Dibuja el cambio de escritorio como en la Mac (ver workspace-swipe.lua): el
// escritorio actual entero, fondo incluido, se desliza y entra el de al lado
// con una franja oscura entre los dos. Debajo de la barra, que queda quieta.
//
// El escritorio actual es una captura de la pantalla, tomada antes de mostrar
// nada (la capa arranca transparente), así el primer cuadro es idéntico a lo
// que se ve. El escritorio de al lado se arma con el fondo y una captura de
// cada una de sus ventanas en su lugar. Hyprland cambia de escritorio recién
// al final, debajo de esta capa, y la capa se va cuando ya lo hizo.
Item {
  id: root

  // Debe coincidir con swipe_event y workspace_swipe_done_function del Lua.
  readonly property string eventName: "omarchy-spaces-slide"
  readonly property string doneFunction: "omarchy_spaces_slide_done"

  property bool active: false
  property int token: 0
  // Escritorio capturado, en el lugar 0 de la tira.
  property int currentId: 0
  // Escritorios de la tira fuera del lugar 0 (position, workspaceId). Es un
  // ListModel para que encadenar swipes no vuelva a crear ni a capturar los
  // escritorios que ya estaban.
  ListModel { id: stripDesktops }
  // Lugar de la tira donde empezó el gesto en curso: 0, o el destino del
  // swipe anterior si el nuevo empezó mientras la tira todavía se movía.
  property int originIndex: 0
  // Lugar de la tira donde termina el deslizamiento.
  property int targetIndex: 0
  // Posición visible de la tira: 0 es el escritorio capturado, 1 el de la
  // derecha entero y -1 el de la izquierda. La mueve el resorte hacia goal.
  property real offset: 0
  property real velocity: 0
  property real goal: 0
  property bool springMoving: false
  // Destino confirmado, esperando que Hyprland cambie de escritorio.
  property int committedId: 0
  // El gesto empezó y el dedo sigue apoyado.
  property bool following: false
  property var targetScreen: null
  property var targetMonitor: null
  property color activeBorderColor: "transparent"
  property color inactiveBorderColor: "transparent"
  property int borderSize: 0

  // Franja oscura entre escritorios, como en la Mac.
  readonly property int desktopGap: 48
  readonly property color gapColor: "#0b0d10"
  // Resorte con amortiguación crítica (sin rebote), en radianes por segundo.
  // Con el dedo apoyado sigue al dedo de cerca pero suaviza los saltos: un
  // golpe rápido que recorre varios escritorios en 50 ms se ve deslizarse.
  // Al soltar es más blando, conserva la velocidad que traía y aterriza en
  // ~0,6 s, como en la Mac, por rápido que haya sido el gesto.
  readonly property real followStiffness: 26
  readonly property real settleStiffness: 11
  readonly property real restDistance: 0.002
  readonly property real restVelocity: 0.02
  // Paso de integración, para que un cuadro largo no desestabilice el resorte.
  readonly property real springStep: 0.004
  // Sin escritorio hacia ese lado, la tira se resiste y no pasa de esto.
  readonly property real edgeResistance: 0.06
  // Si Hyprland no informa el cambio de escritorio, la capa se va igual.
  readonly property int hideTimeoutMs: 600

  // Zona de la barra (reservada arriba del monitor), que no se desliza.
  readonly property int topInset: targetMonitor?.lastIpcObject?.reserved?.[1] ?? 0
  readonly property bool captureReady: currentCapture.hasContent

  // Fondo de escritorio actual de Omarchy, el mismo que usa el selector de
  // ventanas. Los fondos animados (video) quedan como color liso.
  readonly property string backgroundLink: Quickshell.env("HOME") + "/.local/state/omarchy/current/background"
  readonly property var videoExtensions: ["mp4", "webm", "mkv", "mov", "avi", "m4v"]
  property string backgroundPath: ""
  readonly property url backgroundSource: backgroundPath ? "file://" + backgroundPath.split("/").map(encodeURIComponent).join("/") : ""

  Process {
    id: backgroundResolver
    command: ["readlink", "-f", "--", root.backgroundLink]
    stdout: StdioCollector {
      onStreamFinished: {
        const resolved = text.trim()
        const extension = resolved.split(".").pop().toLowerCase()
        root.backgroundPath = resolved && !root.videoExtensions.includes(extension) ? resolved : ""
      }
    }
  }

  Component.onCompleted: backgroundResolver.running = true

  function stripRow(position) {
    for (let row = 0; row < stripDesktops.count; row++) {
      if (stripDesktops.get(row).position === position) return row
    }
    return -1
  }

  // Escritorio que se ve en el lugar position de la tira (0 si no hay).
  function workspaceAt(position) {
    if (position === 0) return currentId
    const row = stripRow(position)
    return row < 0 ? 0 : stripDesktops.get(row).workspaceId
  }

  // Pone el escritorio workspaceId en el lugar position (0 lo saca). El lugar
  // 0 es la captura y no se cambia: devuelve false si no coincide.
  function placeDesktop(position, workspaceId) {
    if (position === 0) return workspaceId === currentId
    const row = stripRow(position)
    if (row >= 0 && workspaceId > 0) {
      if (stripDesktops.get(row).workspaceId !== workspaceId) stripDesktops.setProperty(row, "workspaceId", workspaceId)
    } else if (row >= 0) {
      stripDesktops.remove(row)
    } else if (workspaceId > 0) {
      stripDesktops.append({ position: position, workspaceId: workspaceId })
    }
    return true
  }

  function readBorders(fields) {
    activeBorderColor = fields[0] || "transparent"
    inactiveBorderColor = fields[1] || "transparent"
    borderSize = Number(fields[2]) || 0
  }

  // Prepara la capa sobre el monitor activo y captura la pantalla tal como está.
  // fields: token actual anterior siguiente bordes...
  function begin(fields) {
    hideNow()
    token = Number(fields[0])
    currentId = Number(fields[1])
    stripDesktops.clear()
    placeDesktop(-1, Number(fields[2]))
    placeDesktop(1, Number(fields[3]))
    readBorders(fields.slice(4))
    offset = 0
    velocity = 0
    goal = 0
    originIndex = 0
    targetIndex = 0
    committedId = 0
    Hyprland.refreshMonitors()
    Hyprland.refreshToplevels()
    if (!backgroundResolver.running) backgroundResolver.running = true
    targetMonitor = Hyprland.focusedMonitor
    targetScreen = Quickshell.screens.find(screen => targetMonitor && screen.name === targetMonitor.name)
      || Quickshell.screens[0]
    active = !!targetScreen
    if (active) Qt.callLater(() => currentCapture.captureFrame())
  }

  /**
   * Un swipe nuevo mientras la tira todavía se mueve hacia donde arranca el
   * gesto: sigue en la misma tira, desde donde está y con su velocidad, en
   * lugar de cortar y volver a capturar la pantalla. Devuelve false si la
   * tira no sirve (otro escritorio de partida) y hay que empezar de cero.
   */
  function continueStrip(fields) {
    const startId = Number(fields[1])
    if (!active || !captureReady || following || workspaceAt(targetIndex) !== startId) return false
    const base = targetIndex
    // El lugar 0 es la captura: si cae como vecino, tiene que coincidir.
    if ((base - 1 === 0 && Number(fields[2]) !== currentId) || (base + 1 === 0 && Number(fields[3]) !== currentId)) return false
    hideTimer.stop()
    token = Number(fields[0])
    placeDesktop(base - 1, Number(fields[2]))
    placeDesktop(base + 1, Number(fields[3]))
    readBorders(fields.slice(4))
    originIndex = base
    committedId = 0
    Hyprland.refreshToplevels()
    return true
  }

  function hideNow() {
    springMoving = false
    hideTimer.stop()
    active = false
    following = false
    committedId = 0
  }

  // Sin escritorio hacia ese lado, la tira apenas se mueve.
  function resisted(value) {
    if (value > 0 && !workspaceAt(originIndex + 1)) return Math.min(value * 0.2, edgeResistance)
    if (value < 0 && !workspaceAt(originIndex - 1)) return Math.max(value * 0.2, -edgeResistance)
    return Math.max(-1, Math.min(1, value))
  }

  function moveTo(target) {
    goal = target
    springMoving = true
  }

  // Avanza el resorte dt segundos; al quedar quieto sin dedo, termina.
  function stepSpring(dt) {
    // Animations turned off (omarchy toggle animations): land in one frame.
    if (Commons.Style.duration(100) === 0 && !following) {
      offset = goal
      velocity = 0
      springMoving = false
      settle()
      return
    }
    const stiffness = following ? followStiffness : settleStiffness
    let remaining = Math.min(dt, 0.1)
    while (remaining > 0) {
      const step = Math.min(remaining, springStep)
      const acceleration = stiffness * stiffness * (goal - offset) - 2 * stiffness * velocity
      velocity += acceleration * step
      offset += velocity * step
      remaining -= step
    }
    if (Math.abs(goal - offset) < restDistance && Math.abs(velocity) < restVelocity) {
      offset = goal
      velocity = 0
      springMoving = false
      if (!following) settle()
    }
  }

  FrameAnimation {
    // Hasta tener la captura no se mueve: así arranca desde la pantalla real.
    running: root.active && root.springMoving && root.captureReady
    onTriggered: root.stepSpring(frameTime)
  }

  /**
   * Un atajo repetido mientras la tira se desliza: la tira sigue de largo
   * hasta el nuevo destino, sin cortar ni volver a capturar la pantalla, con
   * los escritorios en orden (ver Strip.extendTarget). Nunca descarta el
   * destino: Lua cambia a ese escritorio cuando la tira termina, y si la tira
   * aterrizara en otro, el cambio sería un salto sin animación.
   */
  function extend(eventToken, destinationId) {
    if (eventToken !== token || !active || !committedId || following || destinationId === committedId) return
    const positions = [0]
    for (let row = 0; row < stripDesktops.count; row++) positions.push(stripDesktops.get(row).position)
    const target = Strip.extendTarget(workspaceAt, positions, targetIndex, committedId, destinationId)
    const index = target.index
    if (target.place) placeDesktop(index, destinationId)
    committedId = destinationId
    targetIndex = index
    hideTimer.stop()
    moveTo(index)
  }

  // Termina el deslizamiento: con destino, pide a Lua el cambio de escritorio y
  // espera a que Hyprland lo haga; sin destino, la capa se va.
  function settle() {
    if (!committedId) {
      hideNow()
      return
    }
    // Siempre se avisa a Lua, aunque no haya que cambiar (se volvió al
    // escritorio de partida): si no, el próximo atajo seguiría esta tira ya
    // cerrada en lugar de empezar una nueva.
    Hyprland.dispatch("function() " + doneFunction + "(" + token + ") end")
    if (shownWorkspaceId === committedId) {
      hideNow()
      return
    }
    hideTimer.restart()
  }

  // La capa se va en cuanto Hyprland muestra el escritorio de destino, si la
  // tira ya llegó (un swipe encadenado cambia de escritorio con la tira en
  // movimiento, y ahí la capa sigue).
  readonly property int shownWorkspaceId: targetMonitor?.activeWorkspace?.id ?? 0
  onShownWorkspaceIdChanged: if (active && committedId && shownWorkspaceId === committedId
    && !(springMoving && captureReady)) hideNow()

  Timer {
    id: hideTimer
    interval: root.hideTimeoutMs
    onTriggered: root.hideNow()
  }

  function handleEvent(phase, fields) {
    if (phase === "start") {
      if (!continueStrip(fields)) begin(fields)
      following = true
      return
    }
    if (phase === "animate") {
      // animate token desde hasta bordes...: el destino va del lado que
      // corresponde según su número.
      const from = Number(fields[1])
      const to = Number(fields[2])
      const forward = to > from
      begin([fields[0], from, forward ? 0 : to, forward ? to : 0, fields[3], fields[4], fields[5]])
      following = false
      committedId = to
      targetIndex = forward ? 1 : -1
      moveTo(targetIndex)
      return
    }
    if (phase === "extend") {
      extend(Number(fields[0]), Number(fields[1]))
      return
    }
    if (Number(fields[0]) !== token || !active) return
    if (phase === "update") {
      const value = Number(fields[1])
      if (!isNaN(value)) moveTo(originIndex + resisted(value))
    } else if (phase === "finish") {
      following = false
      committedId = Number(fields[1]) || 0
      if (committedId && committedId === workspaceAt(originIndex + 1)) targetIndex = originIndex + 1
      else if (committedId && committedId === workspaceAt(originIndex - 1)) targetIndex = originIndex - 1
      else {
        committedId = 0
        targetIndex = originIndex
      }
      moveTo(targetIndex)
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom") return
      const parts = String(event.data).split(" ")
      if (parts[0] !== root.eventName || parts.length < 3) return
      root.handleEvent(parts[1], parts.slice(2))
    }
  }

  // Un escritorio que no se ve: el fondo y cada ventana en su lugar, con su borde.
  Component {
    id: composedDesktop
    Item {
      id: desktop
      property int workspaceId: 0
      readonly property var windows: Hyprland.toplevels.values.filter(toplevel => toplevel.workspace?.id === desktop.workspaceId)
      // La ventana que va a quedar enfocada lleva el borde activo.
      readonly property var focusedWindow: windows.reduce((best, toplevel) => {
        const history = toplevel.lastIpcObject?.focusHistoryID ?? 1e9
        return !best || history < (best.lastIpcObject?.focusHistoryID ?? 1e9) ? toplevel : best
      }, null)

      Rectangle { anchors.fill: parent; color: "#141a22" }
      Image {
        y: -root.topInset
        width: root.targetScreen?.width ?? 0
        height: root.targetScreen?.height ?? 0
        source: root.active ? root.backgroundSource : ""
        sourceSize: Qt.size(width, height)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        visible: status === Image.Ready
      }

      Repeater {
        model: desktop.windows
        delegate: Rectangle {
          id: windowCard
          required property var modelData
          readonly property var details: modelData.lastIpcObject
          readonly property bool known: !!(details?.at && details?.size)
          visible: known
          x: known ? details.at[0] - (root.targetScreen?.x ?? 0) - root.borderSize : 0
          y: known ? details.at[1] - (root.targetScreen?.y ?? 0) - root.topInset - root.borderSize : 0
          width: known ? details.size[0] + 2 * root.borderSize : 0
          height: known ? details.size[1] + 2 * root.borderSize : 0
          // Las flotantes arriba de las demás y, entre iguales, la enfocada más reciente.
          z: (details?.floating ? 10000 : 0) - (details?.focusHistoryID ?? 0)
          color: modelData === desktop.focusedWindow ? root.activeBorderColor : root.inactiveBorderColor

          ScreencopyView {
            id: windowCapture
            anchors { fill: parent; margins: root.borderSize }
            captureSource: windowCard.modelData.wayland ?? null
            live: false
            Component.onCompleted: Qt.callLater(function() {
              if (root.active && windowCapture.captureSource) windowCapture.captureFrame()
            })
          }
        }
      }
    }
  }

  PanelWindow {
    id: panel
    visible: root.active
    screen: root.targetScreen
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-spaces-slide"

    // Debajo de la barra. Hasta tener la captura no se dibuja nada, así se
    // sigue viendo la pantalla real.
    Item {
      id: viewport
      y: root.topInset
      width: panel.width
      height: panel.height - root.topInset
      clip: true
      visible: root.captureReady

      Rectangle { anchors.fill: parent; color: root.gapColor }

      Item {
        id: strip
        readonly property real step: viewport.width + root.desktopGap
        x: -root.offset * step
        width: viewport.width
        height: viewport.height

        // Escritorio actual: la pantalla capturada, sin la barra.
        Item {
          width: viewport.width
          height: viewport.height
          clip: true
          ScreencopyView {
            id: currentCapture
            y: -root.topInset
            width: root.targetScreen?.width ?? 0
            height: root.targetScreen?.height ?? 0
            captureSource: root.active ? root.targetScreen : null
            live: false
          }
        }

        Repeater {
          model: stripDesktops
          delegate: Loader {
            required property int position
            required property int workspaceId
            active: root.active
            x: position * strip.step
            width: viewport.width
            height: viewport.height
            sourceComponent: composedDesktop
            onLoaded: item.workspaceId = Qt.binding(() => workspaceId)
          }
        }
      }
    }
  }

  IpcHandler {
    target: "gmodarelli.spaces.slide"
    function status(): string {
      const desktops = []
      for (let row = 0; row < stripDesktops.count; row++) desktops.push(stripDesktops.get(row))
      return JSON.stringify({ active: root.active, token: root.token, current: root.currentId, desktops: desktops,
        origin: root.originIndex, target: root.targetIndex, offset: root.offset, goal: root.goal,
        moving: root.springMoving, committed: root.committedId, captureReady: root.captureReady,
        topInset: root.topInset, background: root.backgroundPath })
    }
  }
}
