import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons as Commons
import "lib/spaces.js" as Spaces
import "lib/layout.js" as Layout

// Selector de ventanas del escritorio, con las ventanas en la posición y el
// tamaño que tienen en pantalla para reconocerlas por dónde están. Dos modos:
// grid (Alt + Tab o tres dedos hacia arriba), una tarjeta por ventana con el
// monitor en miniatura, y single (Alt + `), una sola ventana a la vez.
// En los dos modos, como Mission Control, la ventana sale de su lugar en
// pantalla y se desliza hasta su tarjeta o la miniatura (reveal va de 0 a 1), y
// al elegir vuelve a su lugar. En single, cambiar de ventana es un fundido.
//
// En grid, arriba está la barra de escritorios de Mission Control: los nombres
// de los escritorios, que se agrandan a miniaturas al acercar el mouse al borde
// de arriba, con un segundo deslizamiento de tres dedos hacia arriba, al
// arrastrar una ventana o al abrir con Ctrl + Super + flecha arriba. Clic en un
// escritorio va a él; soltar una ventana encima la manda ahí; el "+" agrega un
// escritorio, la "x" de cada uno lo quita, arrastrar un escritorio sobre otro
// lo lleva a ese lugar y doble clic en el nombre lo renombra
// (workspace-desktops.lua, que guarda los nombres en namesFile).
Item {
  id: root

  // Injected by omarchy-shell when the plugin loads.
  property string omarchyPath: ""
  property var shell: null
  property var manifest: null

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property bool opened: false
  readonly property var workspace: Hyprland.focusedMonitor?.activeWorkspace ?? Hyprland.focusedWorkspace
  property var targetScreen: null
  readonly property var windows: workspace ? workspace.toplevels.values : []
  property real latestSerial: 0
  property real activeGesture: 0
  property real cancelledGesture: 0
  property int initialIndex: -1
  property int currentIndex: -1
  property string mode: "grid"
  // De dónde vino la apertura: "keyboard" (Alt + Tab, Alt + `, con Alt
  // apretado), "touchpad" o "shortcut" (Ctrl + Super + flecha arriba). Fuera de
  // "keyboard" el selector toma el teclado para Escape, flechas y Enter.
  property string source: "keyboard"
  readonly property bool ownsKeyboard: source !== "keyboard"

  // Barra de escritorios: false muestra solo los nombres y true las miniaturas.
  property bool spacesExpanded: false
  property real spacesReveal: spacesExpanded ? 1 : 0
  Behavior on spacesReveal { NumberAnimation { duration: Commons.Style.duration(root.spacesDuration); easing.type: Easing.OutCubic } }
  readonly property int spacesDuration: 260
  // Deslizamiento hacia arriba con la grilla ya abierta: agranda la barra.
  property bool spacesSwipe: false
  readonly property var monitorName: Hyprland.focusedMonitor?.name ?? ""
  readonly property int currentWorkspaceId: workspace?.id ?? 0
  readonly property var spaces: Spaces.spacesFor(Hyprland.workspaces.values.map(item => ({ id: item.id, monitor: item.monitor?.name ?? "" })),
    targetScreen?.name ?? monitorName, currentWorkspaceId)

  // Ventana que se está arrastrando hacia un escritorio, dónde está el puntero
  // (en el panel), de qué punto de la ventana se la tomó (0 a 1) y el
  // escritorio de la barra que tiene debajo (0 si ninguno).
  property var draggedWindow: null
  property point dragPoint: Qt.point(0, 0)
  property point dragGrab: Qt.point(0.5, 0.5)
  // Tamaño de la ventana al empezar a arrastrarla: su tarjeta sale de la
  // grilla y deja de ser la referencia.
  property size dragSize: Qt.size(1, 1)
  // Ventana que vuelve a su tarjeta después de soltarla fuera de un escritorio.
  property var returningWindow: null
  property int dropTargetId: 0
  // Ventana soltada sobre otro escritorio: oculta hasta que Hyprland la saca
  // de este, para que no vuelva un instante a su tarjeta.
  property var droppedWindow: null
  onWindowsChanged: if (droppedWindow && !windows.includes(droppedWindow)) droppedWindow = null
  // Movimiento mínimo, en píxeles, para que apretar una tarjeta sea arrastrar.
  readonly property int dragThreshold: 8
  // Encima de un escritorio la ventana se achica, como en la Mac.
  readonly property real dragScale: dropTargetId ? 0.45 : 0.85

  // Escritorio de la barra que se está arrastrando para reordenarlo, cuánto se
  // corrió del lugar donde se lo tomó y el escritorio cuyo lugar va a tomar.
  property int draggedSpaceId: 0
  property real spaceDragOffset: 0
  property int spaceDropId: 0
  readonly property int draggedSpaceIndex: spaces.findIndex(item => item.id === draggedSpaceId)
  readonly property int spaceDropIndex: spaces.findIndex(item => item.id === spaceDropId)
  // Soltado, el escritorio termina de ir a su lugar mientras Hyprland lo
  // reordena; la barra se rearma cuando llegan los escritorios nuevos.
  property bool spacesSettling: false
  readonly property int spacesSpacing: 18
  // Al reordenar, Hyprland cambia varios números seguidos y la barra se rearma
  // con miniaturas que tienen que volver a capturarse: mientras tanto se
  // muestra una foto de la barra ya ordenada (frozenSpaces), que se va cuando
  // las miniaturas nuevas están listas.
  property url frozenSpaces: ""
  // Tiempo para que el escritorio soltado termine de deslizarse a su lugar
  // antes de sacar la foto, y para que las miniaturas nuevas se capturen.
  readonly property int spacesSlideMs: 170
  // La foto se va cuando todas las miniaturas tienen sus capturas y su fondo
  // (se revisa cada spacesReadyPollMs, hasta spacesReadyMaxMs), fundiéndose en
  // spacesUnfreezeMs para que cualquier diferencia no se vea de golpe.
  readonly property int spacesReadyPollMs: 30
  readonly property int spacesReadyMaxMs: 700
  readonly property int spacesUnfreezeMs: 120
  property real frozenOpacity: 1
  property bool spacesUnfreezing: false
  // Las animaciones de la barra, apagadas mientras se rearma debajo de la foto.
  property bool spacesAnimated: true
  /**
   * Llegaron los escritorios reordenados: el arrastre se limpia ya, debajo de
   * la foto y sin animar. El escritorio arrastrado se identifica por su número,
   * que Hyprland acaba de cambiar, así que dejarlo hasta sacar la foto movería
   * a otro escritorio y lo haría volver a su lugar con animación.
   */
  onSpacesChanged: if (spacesSettling && frozenSpaces.toString()) {
    spacesAnimated = false
    draggedSpaceId = 0
    spaceDragOffset = 0
    spaceDropId = 0
    unfreezeTimer.restart()
  }

  // Escritorio cuyo nombre se está editando (0 si ninguno).
  property int renamingSpaceId: 0
  // Nombres propios de los escritorios (id -> nombre), de workspace-desktops.lua.
  readonly property string namesFile: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy-spaces/desktop-names"
  property var spaceNames: ({})

  FileView {
    id: namesView
    path: root.namesFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.spaceNames = Spaces.parseNames(text())
    onLoadFailed: root.spaceNames = ({})
  }

  // Al ir a otro escritorio el selector se desvanece en lugar de devolver las
  // ventanas a su lugar, que ya no es el que se ve.
  property real fade: 1

  // Avance de la transición de la grilla: 0 deja cada ventana en su lugar real
  // de la pantalla y 1 en su tarjeta. Con el touchpad sigue al dedo.
  property real reveal: 0
  // La grilla vuelve a 0 antes de cerrarse.
  property bool closing: false
  // Deslizando hacia abajo con la grilla abierta, que la cierra con el dedo.
  property bool swipeClosing: false
  // Deslizamiento que no le toca al selector (arriba con la grilla ya abierta).
  property bool swipeIgnored: false
  // Duración de una transición completa, como Mission Control.
  readonly property int revealDuration: 380
  // En single, el fundido entre una ventana y la siguiente, y el tamaño desde
  // el que crece la nueva.
  readonly property int singleSwitchDuration: 220
  readonly property real singleSwitchScale: 0.94
  // Avance mínimo del dedo para que la grilla quede abierta (o se cierre) al
  // soltar; por debajo vuelve a como estaba.
  readonly property real swipeCommitProgress: 0.25
  // Debe coincidir con swipe_event de workspace-overview.lua.
  readonly property string swipeEventName: "omarchy-spaces-overview"

  // Lado mínimo, en píxeles de la miniatura, de una ventana muy chica, para
  // que se pueda ver y clickear.
  readonly property int minimumWindowSide: 36

  // Fondo de escritorio actual de Omarchy: un enlace que Omarchy cambia al
  // elegir otro fondo o tema. Se resuelve al abrir el selector para mostrar
  // siempre el fondo vigente detrás de las ventanas.
  readonly property string backgroundLink: Quickshell.env("HOME") + "/.local/state/omarchy/current/background"
  // Extensiones de fondos animados, que Image no puede dibujar: con ellos
  // queda el color liso.
  readonly property var videoExtensions: ["mp4", "webm", "mkv", "mov", "avi", "m4v"]
  property string backgroundPath: ""
  readonly property url backgroundSource: backgroundPath ? "file://" + backgroundPath.split("/").map(encodeURIComponent).join("/") : ""
  // Un solo tamaño de decodificación para todas las miniaturas, para que
  // compartan la misma imagen en la caché de Qt en lugar de decodificar una
  // por tarjeta.
  readonly property size backgroundDecodeSize: Qt.size(Math.round((targetScreen?.width ?? 1920) * 0.5),
    Math.round((targetScreen?.height ?? 1080) * 0.5))

  function refreshBackground() {
    if (!backgroundResolver.running) backgroundResolver.running = true
  }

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

  Component.onCompleted: refreshBackground()

  /**
   * Abre el selector, o retoma uno que se estaba cerrando. Con animate, la
   * grilla arranca con las ventanas en su lugar y se despliega sola; sin él,
   * reveal queda donde lo deje el dedo.
   */
  function open(animate) {
    if (opened) {
      if (closing) {
        closing = false
        if (animate) animateReveal(1)
      }
      return
    }
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
    const monitor = Hyprland.focusedMonitor
    refreshBackground()
    targetScreen = Quickshell.screens.find(screen => monitor && screen.name === monitor.name)
      || Quickshell.screens[0]
    revealAnimation.stop()
    fadeAnimation.stop()
    fade = 1
    closing = false
    reveal = 0
    spacesExpanded = false
    resetDrag()
    opened = !!targetScreen
    if (opened && animate) animateReveal(1)
  }

  function animateReveal(target) {
    revealAnimation.stop()
    revealAnimation.to = target
    // Un tramo parcial (el dedo soltó a mitad) tarda lo proporcional.
    revealAnimation.duration = Commons.Style.duration(Math.max(120, revealDuration * Math.abs(target - reveal)))
    revealAnimation.start()
  }

  // Cierra devolviendo cada ventana a su lugar; un selector que todavía no se
  // desplegó se cierra en el acto.
  function close() {
    if (!opened) return
    if (reveal <= 0) {
      revealAnimation.stop()
      closing = false
      opened = false
      return
    }
    closing = true
    animateReveal(0)
  }

  NumberAnimation {
    id: revealAnimation
    target: root
    property: "reveal"
    easing.type: Easing.OutCubic
    onFinished: if (root.closing && root.reveal <= 0) {
      root.closing = false
      root.opened = false
    }
  }

  function select(window) {
    if (!window || !root.windows.includes(window)) return
    const address = String(window.address || "").replace(/^0x/, "")
    if (!/^[0-9a-f]+$/i.test(address)) return
    // La elegida vuelve a su lugar por encima de las demás.
    root.currentIndex = root.windows.indexOf(window)
    // Primero se suelta el teclado (dismiss pasa a closing): mientras la capa
    // lo tiene en exclusiva, Hyprland ignora cualquier cambio de foco.
    root.dismiss()
    pendingFocus.start(address)
  }

  /**
   * Enfoca la ventana elegida apenas Hyprland lo acepta: la capa suelta el
   * teclado en su próximo commit, no en el acto, así que reintenta cada
   * intervalo hasta ver la ventana activa o agotar los intentos.
   */
  Timer {
    id: pendingFocus
    property string address: ""
    property int attempts: 0
    readonly property int maximumAttempts: 20
    interval: 25
    repeat: true
    triggeredOnStart: true

    function start(target) {
      address = target
      attempts = 0
      restart()
    }

    function focused() {
      return String(Hyprland.activeToplevel?.address ?? "").replace(/^0x/, "") === address
    }

    onTriggered: {
      if (attempts > 0 && focused()) {
        stop()
        return
      }
      if (attempts >= maximumAttempts) {
        console.warn("workspace-overview: Hyprland no enfocó la ventana 0x" + address + " tras " + attempts + " intentos")
        stop()
        return
      }
      attempts++
      Hyprland.dispatch('hl.dsp.focus({ window = "address:0x' + address + '" })')
      Hyprland.dispatch('hl.dsp.window.bring_to_top()')
    }
  }

  // Cerrar con el mouse sale también del submap del selector: Hyprland no
  // dispara el atajo de soltar Alt después de un clic, y sin esto el próximo
  // Alt + Tab seguiría el gesto ya cancelado.
  function dismiss() {
    cancelledGesture = activeGesture
    close()
    Hyprland.dispatch('hl.dsp.submap("reset")')
  }

  function activeWindowIndex() {
    return windows.findIndex(window => window === Hyprland.activeToplevel || window.activated)
  }

  /**
   * Tres dedos en el touchpad (workspace-overview.lua). direction "up" abre la
   * grilla siguiendo al dedo y "down" la cierra; progress es el avance del
   * dedo en esa dirección, de 0 a 1. Al soltar, la grilla termina de abrirse o
   * de cerrarse si el dedo pasó swipeCommitProgress, y si no vuelve atrás.
   */
  function handleSwipe(direction, phase, progress) {
    if (phase === "start") {
      swipeClosing = direction === "down" && opened && mode === "grid"
      swipeIgnored = direction === "up" ? opened && !closing : !swipeClosing
      // Otro deslizamiento hacia arriba con la grilla abierta agranda la barra
      // de escritorios, como en la Mac.
      spacesSwipe = swipeIgnored && direction === "up" && mode === "grid"
      if (swipeIgnored) return
      revealAnimation.stop()
      closing = false
      if (!swipeClosing) {
        mode = "grid"
        source = "touchpad"
        open(false)
        currentIndex = activeWindowIndex()
        reveal = progress
      }
      return
    }
    if (swipeIgnored) {
      if (spacesSwipe && phase === "finish" && progress >= swipeCommitProgress) spacesExpanded = true
      return
    }
    if (!opened) return
    if (phase === "update") {
      reveal = swipeClosing ? 1 - progress : progress
      return
    }
    // Abrir y cerrar se confirman igual; si no se confirma, vuelve a como estaba.
    const committed = phase === "finish" && progress >= swipeCommitProgress
    const keepOpen = swipeClosing ? !committed : committed
    if (keepOpen) animateReveal(1)
    else close()
  }

  /**
   * Ctrl + Super + flecha arriba: abre la grilla con la barra de escritorios
   * ya agrandada, o la cierra si está abierta, como Ctrl + flecha arriba en
   * la Mac.
   */
  function toggleMissionControl() {
    if (opened && !closing) {
      dismiss()
      return
    }
    mode = "grid"
    source = "shortcut"
    open(true)
    currentIndex = activeWindowIndex()
    spacesExpanded = true
  }

  function resetDrag() {
    draggedWindow = null
    dropTargetId = 0
    draggedSpaceId = 0
    spaceDragOffset = 0
    spaceDropId = 0
    spacesSettling = false
    renamingSpaceId = 0
  }

  function beginDrag(window, grab, frameSize) {
    dragSize = frameSize
    returningWindow = null
    draggedWindow = window
    dragGrab = Qt.point(Math.max(0, Math.min(1, grab.x)), Math.max(0, Math.min(1, grab.y)))
    spacesExpanded = true
  }

  // Lugar de cada escritorio de la barra, en coordenadas del panel.
  function spaceBoxes() {
    const boxes = []
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (!item) continue
      // Lugar en la fila, sin el corrimiento del arrastre: así el destino no
      // cambia mientras los escritorios se abren paso.
      const corner = spacesRow.mapToItem(flyingLayer, item.x, item.y)
      boxes.push({ id: item.modelData.id, x: corner.x, y: corner.y, width: item.width, height: item.height })
    }
    return boxes
  }

  function updateDrag(point) {
    dragPoint = point
    dropTargetId = Spaces.spaceAt(spaceBoxes(), point.x, point.y)
  }

  /**
   * Suelta la ventana arrastrada: encima de otro escritorio la manda ahí sin
   * seguirla; encima del "+", a un escritorio nuevo. Si no, vuelve a su tarjeta.
   */
  function endDrag() {
    const window = draggedWindow
    const space = spaces.find(item => item.id === dropTargetId)
    if (!window || !space || space.id === currentWorkspaceId) {
      // Vuelve a la grilla: las demás le hacen lugar y ella se desliza al suyo.
      returningWindow = window
      returnTimer.restart()
      resetDrag()
      return
    }
    resetDrag()
    const command = space.isNew
      ? Spaces.addDesktopCommand(targetScreen?.name ?? monitorName, window.address)
      : Spaces.moveWindowCommand(window.address, space.id)
    if (!command) {
      console.warn("workspace-overview: no se pudo mover la ventana " + window.address + " al escritorio " + space.id)
      return
    }
    droppedWindow = window
    droppedTimer.restart()
    Hyprland.dispatch(command)
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  Timer {
    id: returnTimer
    interval: cardGrid.relayoutMs + 60
    onTriggered: root.returningWindow = null
  }

  // Si Hyprland no la mueve, la ventana soltada vuelve a verse.
  Timer {
    id: droppedTimer
    interval: 800
    onTriggered: root.droppedWindow = null
  }

  // El "+" agrega un escritorio vacío al final, sin ir a él, como en la Mac.
  function addSpace() {
    Hyprland.dispatch(Spaces.addDesktopCommand(targetScreen?.name ?? monitorName, ""))
    Hyprland.refreshWorkspaces()
  }

  function finishSpaceDrag() {
    settleTimer.stop()
    commitTimer.stop()
    unfreezeTimer.stop()
    unfreezeAnimation.stop()
    frozenOpacity = 1
    spacesUnfreezing = false
    spacesSettling = false
    draggedSpaceId = 0
    spaceDragOffset = 0
    spaceDropId = 0
    frozenSpaces = ""
    spacesAnimated = true
  }

  /**
   * Suelta un escritorio arrastrado: si quedó sobre otro, se desliza hasta ese
   * lugar y Hyprland lo reordena; si no, vuelve al suyo.
   */
  function endSpaceDrag() {
    const command = Spaces.moveDesktopCommand(draggedSpaceId, spaceDropId)
    if (!command) {
      finishSpaceDrag()
      return
    }
    const from = spaceItems.itemAt(draggedSpaceIndex)
    const to = spaceItems.itemAt(spaceDropIndex)
    if (from && to) spaceDragOffset = to.x - from.x + (spaceDropIndex > draggedSpaceIndex ? to.width - from.width : 0)
    spacesSettling = true
    commitTimer.command = command
    commitTimer.restart()
  }

  // Con el escritorio ya en su lugar, congela la barra y pide el reordenado.
  Timer {
    id: commitTimer
    property string command: ""
    interval: root.spacesSlideMs
    onTriggered: spacesRow.grabToImage(result => {
      if (!root.spacesSettling) return
      root.frozenSpaces = result.url
      settleTimer.restart()
      Hyprland.dispatch(command)
      Hyprland.refreshWorkspaces()
      Hyprland.refreshToplevels()
    })
  }

  function spacesReady() {
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (item && !item.thumbnailReady()) return false
    }
    return true
  }

  // La barra nueva ya se armó: espera a que se capturen las miniaturas y
  // después funde la foto.
  Timer {
    id: unfreezeTimer
    property int elapsed: 0
    interval: root.spacesReadyPollMs
    repeat: true
    onRunningChanged: if (running) elapsed = 0
    onTriggered: {
      elapsed += interval
      if (!root.spacesReady() && elapsed < root.spacesReadyMaxMs) return
      stop()
      root.spacesUnfreezing = true
      unfreezeAnimation.start()
    }
  }

  NumberAnimation {
    id: unfreezeAnimation
    target: root
    property: "frozenOpacity"
    from: 1
    to: 0
    duration: Commons.Style.duration(root.spacesUnfreezeMs)
    onFinished: root.finishSpaceDrag()
  }

  // Si Hyprland no reordena (o no avisa), la barra vuelve a como estaba.
  Timer {
    id: settleTimer
    interval: 800
    onTriggered: root.finishSpaceDrag()
  }

  function startRename(workspaceId) {
    // Para escribir el nombre el selector necesita el teclado.
    source = "shortcut"
    renamingSpaceId = workspaceId
  }

  function finishRename(workspaceId, name) {
    if (renamingSpaceId !== workspaceId) return
    renamingSpaceId = 0
    const command = Spaces.renameDesktopCommand(workspaceId, name)
    if (command) Hyprland.dispatch(command)
  }

  function updateSpaceDrag(point) {
    // El arrastrado está debajo del puntero: cuenta el que queda abajo de él.
    const target = Spaces.spaceAt(spaceBoxes().filter(box => box.id !== draggedSpaceId), point.x, point.y)
    const space = spaces.find(item => item.id === target)
    spaceDropId = space && !space.isNew && target !== draggedSpaceId ? target : 0
  }

  function removeSpace(workspaceId) {
    const command = Spaces.removeDesktopCommand(workspaceId)
    if (!command) return
    Hyprland.dispatch(command)
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  /**
   * Va a un escritorio de la barra: el selector suelta el teclado, se
   * desvanece y Hyprland muestra el escritorio (reintenta como pendingFocus,
   * porque mientras la capa tiene el teclado Hyprland puede ignorar el cambio).
   */
  function goToSpace(workspaceId) {
    if (!(workspaceId > 0)) return
    cancelledGesture = activeGesture
    closing = true
    revealAnimation.stop()
    Hyprland.dispatch('hl.dsp.submap("reset")')
    fadeAnimation.start()
    pendingWorkspace.start(workspaceId)
  }

  NumberAnimation {
    id: fadeAnimation
    target: root
    property: "fade"
    from: 1
    to: 0
    duration: Commons.Style.duration(180)
    easing.type: Easing.OutCubic
    onFinished: {
      root.opened = false
      root.closing = false
      root.reveal = 0
      root.fade = 1
    }
  }

  Timer {
    id: pendingWorkspace
    property int workspaceId: 0
    property int attempts: 0
    readonly property int maximumAttempts: 20
    interval: 25
    repeat: true
    triggeredOnStart: true

    function start(target) {
      workspaceId = target
      attempts = 0
      restart()
    }

    onTriggered: {
      if (attempts > 0 && (Hyprland.focusedMonitor?.activeWorkspace?.id ?? 0) === workspaceId) {
        stop()
        return
      }
      if (attempts >= maximumAttempts) {
        console.warn("workspace-overview: Hyprland no mostró el escritorio " + workspaceId + " tras " + attempts + " intentos")
        stop()
        return
      }
      attempts++
      Hyprland.dispatch(Spaces.focusWorkspaceCommand(workspaceId))
    }
  }

  // Cambio de escritorio con la vista abierta (workspace-swipe.lua): como en
  // Mission Control, la vista no se cierra; las ventanas del escritorio que se
  // va salen hacia un costado (una foto) y las del nuevo entran desde el otro.
  readonly property string switcherEventName: "omarchy-spaces-switcher"
  readonly property string overviewSwitchEventName: "omarchy-spaces-overview-switch"
  readonly property string swipeDoneFunction: "omarchy_spaces_slide_done"
  readonly property string overviewVisibleGlobal: "omarchy_spaces_overview_visible"
  readonly property bool handlesSwitches: opened && !closing
  onHandlesSwitchesChanged: Hyprland.dispatch("function() " + overviewVisibleGlobal + " = " + handlesSwitches + " end")
  readonly property int switchMs: 320
  // Parte del ancho que se corren las ventanas al cambiar.
  readonly property real switchShift: 0.25
  // 1: el nuevo está a la derecha (las ventanas se van a la izquierda).
  property int switchDirection: 1
  property real switchProgress: 1
  property url outgoingCards: ""
  property url outgoingWindows: ""
  readonly property real incomingX: switchDirection * switchShift * panel.width * (1 - switchProgress)
  readonly property real outgoingX: -switchDirection * switchShift * panel.width * switchProgress

  NumberAnimation {
    id: switchAnimation
    target: root
    property: "switchProgress"
    from: 0
    to: 1
    duration: Commons.Style.duration(root.switchMs)
    easing.type: Easing.OutCubic
    onFinished: {
      root.outgoingCards = ""
      root.outgoingWindows = ""
    }
  }

  function finishSwitch(token) {
    Hyprland.dispatch("function() " + swipeDoneFunction + "(" + token + ") end")
  }

  /** Foto de las ventanas actuales, después el cambio real y el deslizamiento. */
  function beginSwitch(token, fromId, toId) {
    if (!handlesSwitches || mode !== "grid" || reveal < 1) {
      finishSwitch(token)
      return
    }
    resetDrag()
    returningWindow = null
    const grabbed = cardGrid.grabToImage(cardsResult => {
      flyingLayer.grabToImage(windowsResult => {
        switchAnimation.stop()
        outgoingCards = cardsResult.url
        outgoingWindows = windowsResult.url
        switchDirection = toId > fromId ? 1 : -1
        switchProgress = 0
        finishSwitch(token)
        switchAnimation.start()
      })
    })
    if (!grabbed) finishSwitch(token)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom") return
      const parts = String(event.data).split(" ")
      if (parts[0] === root.switcherEventName) {
        if (parts[1] === "mission-control") root.toggleMissionControl()
        else if (parts[1] === "gesture" && parts.length >= 7)
          root.handleGesture(Number(parts[2]), Number(parts[3]), Number(parts[4]), parts[5] === "true", parts[6])
        return
      }
      if (parts[0] === root.overviewSwitchEventName && parts.length >= 4) {
        root.beginSwitch(Number(parts[1]), Number(parts[2]), Number(parts[3]))
        return
      }
      if (parts[0] !== root.swipeEventName || parts.length < 4) return
      const progress = Number(parts[3])
      root.handleSwipe(parts[1], parts[2], isNaN(progress) ? 0 : Math.max(0, Math.min(1, progress)))
    }
  }

  // Abierta desde el touchpad no hay Alt que soltar: el teclado elige.
  function moveSelection(offset) {
    const count = windows.length
    if (!count) return
    currentIndex = ((Math.max(0, currentIndex) + offset) % count + count) % count
  }

  /**
   * Geometría de una ventana relativa al monitor, en píxeles lógicos, a partir
   * de `at` y `size` de `hyprctl clients`. Devuelve null si Hyprland todavía
   * no la informó.
   */
  function geometryOf(window) {
    const details = window?.lastIpcObject
    const position = details?.at
    const size = details?.size
    if (!targetScreen || !position || !size) return null
    return { x: position[0] - targetScreen.x, y: position[1] - targetScreen.y, width: size[0], height: size[1] }
  }

  // Alt + Tab, Alt + Shift + Tab and Alt + ` (hypr/overview.lua): one call per
  // Tab press and one more, with finish, when Alt is released.
  function handleGesture(serial, identifier, steps, finish, mode) {
      if (serial <= root.latestSerial || identifier === root.cancelledGesture) return
      root.latestSerial = serial
      if (identifier !== root.activeGesture) {
        root.activeGesture = identifier
        // Un selector ya abierto (por ejemplo, desde el touchpad) se reusa:
        // Tab avanza desde la ventana que tiene marcada, sin cerrarlo y
        // volverlo a abrir. Pasa a manejarlo el teclado, así que suelta el
        // teclado que había tomado para Escape, flechas y Enter.
        const reuse = root.opened && !root.closing && root.currentIndex >= 0
        root.source = "keyboard"
        if (!root.opened) root.mode = mode === "single" ? "single" : "grid"
        root.initialIndex = reuse ? root.currentIndex : root.activeWindowIndex()
      }
      const count = root.windows.length
      // steps es negativo al recorrer hacia atrás (Alt + Shift + Tab).
      const index = count ? ((root.initialIndex + steps) % count + count) % count : -1
      if (finish) {
        if (index >= 0) root.select(root.windows[index])
        else root.close()
      } else {
        root.open(true)
        // Uno que quedó a medio abrir (el dedo soltó a mitad) termina de abrirse.
        if (root.reveal < 1 && !revealAnimation.running) root.animateReveal(1)
        root.currentIndex = index
      }
  }

  IpcHandler {
    target: "gmodarelli.spaces"
    function missionControl(): void {
      root.toggleMissionControl()
    }
    function status(): string {
      let previews = 0
      const placed = []
      for (let index = 0; index < windowCards.count; index++) {
        const card = windowCards.itemAt(index)
        if (!card) continue
        if (card.previewReady) previews++
        placed.push(card.windowBox)
      }
      return JSON.stringify({ opened: root.opened, reveal: root.reveal, closing: root.closing, source: root.source, workspace: root.workspace?.lastIpcObject?.id ?? root.workspace?.id,
        mode: root.mode, windows: root.windows.length, selected: root.currentIndex,
        selectedAddress: String(root.windows[root.currentIndex]?.address ?? ""), previews,
        background: root.backgroundPath, backdropReady: backdropImage.status === Image.Ready, backgroundReady: (root.mode === "single" ? singleBackground : windowCards.itemAt(0)?.backgroundImage)?.item?.status === Image.Ready,
        columns: cardGrid.columns, card: [Math.round(cardGrid.cardWidth), Math.round(cardGrid.cardHeight)], placed,
        spaces: root.spaces, spacesExpanded: root.spacesExpanded, spacesReveal: root.spacesReveal, spaceBoxes: root.spaceBoxes(),
        dragging: String(root.draggedWindow?.address ?? ""), dropTarget: root.dropTargetId })
    }
  }

  // El fondo de escritorio dentro de un monitor en miniatura, recortado para
  // cubrirlo igual que en pantalla. Sin fondo resuelto queda el color liso del
  // monitor.
  Component {
    id: desktopBackground
    Image {
      visible: status === Image.Ready
      source: root.opened ? root.backgroundSource : ""
      sourceSize: root.backgroundDecodeSize
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      smooth: true
    }
  }

  PanelWindow {
    id: panel
    visible: root.opened
    screen: root.targetScreen
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Abierto desde el touchpad toma el teclado para Escape, flechas y Enter;
    // con Alt + Tab lo maneja Hyprland, así que no lo toma.
    WlrLayershell.keyboardFocus: root.opened && root.ownsKeyboard && !root.closing
      ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-spaces-overview"

    // Al ir a otro escritorio desde la barra, todo se desvanece junto.
    Binding { target: panel.contentItem; property: "opacity"; value: root.fade }

    Item {
      focus: true
      Keys.onPressed: event => {
        if (!root.ownsKeyboard) return
        if (event.key === Qt.Key_Escape) root.dismiss()
        else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) root.select(root.windows[root.currentIndex])
        else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) root.moveSelection(1)
        else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) root.moveSelection(-1)
        else return
        event.accepted = true
      }
    }

    // Detrás del selector, el fondo de escritorio difuminado en lugar de las
    // ventanas reales, con un velo oscuro para que se lean las tarjetas. Sin
    // fondo resuelto queda solo el velo, más opaco, sobre el escritorio. En
    // grid aparece junto con la grilla, así al principio se ven las ventanas
    // reales.
    Item {
      anchors.fill: parent
      opacity: root.reveal

      Image {
        id: backdropImage
        anchors.fill: parent
        visible: false
        source: root.opened ? root.backgroundSource : ""
        sourceSize: root.backgroundDecodeSize
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
      }
      MultiEffect {
        anchors.fill: parent
        visible: backdropImage.status === Image.Ready
        source: backdropImage
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1.0
        blurMax: 64
      }
      Rectangle { anchors.fill: parent; color: backdropImage.status === Image.Ready ? "#99192029" : "#d1192029" }
    }
    MouseArea { anchors.fill: parent; onClicked: root.dismiss() }

    // Barra de escritorios de Mission Control (solo en grid).
    Item {
      id: spacesBar
      visible: root.mode === "grid"
      opacity: root.reveal
      readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
      readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
      readonly property real thumbnailHeight: Math.round(Math.min(150, panel.height * 0.13))
      // En píxeles enteros, para que la foto de la barra (frozenSpaces) y la
      // barra real se dibujen igual de nítidas.
      readonly property real thumbnailWidth: Math.round(thumbnailHeight * screenWidth / screenHeight)
      readonly property real labelHeight: 30
      readonly property real thumbnailGap: 8
      x: 0
      y: 14
      width: panel.width
      height: labelHeight + (thumbnailHeight + thumbnailGap) * root.spacesReveal

      // Acercar el mouse al borde de arriba agranda la barra. No toma clics:
      // pasan a los escritorios o, fuera de ellos, cierran el selector.
      MouseArea {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        anchors.topMargin: -spacesBar.y
        height: spacesBar.y + spacesBar.height
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onContainsMouseChanged: if (containsMouse && root.opened && !root.closing) root.spacesExpanded = true
      }

      // La foto de la barra mientras Hyprland reordena (ver frozenSpaces).
      // Sin interpolar: en una posición entera se ve igual que la barra real.
      Image {
        x: spacesRow.x
        y: spacesRow.y
        z: 1
        visible: !!root.frozenSpaces.toString()
        opacity: root.frozenOpacity
        source: root.frozenSpaces
        asynchronous: false
        cache: false
        smooth: false
      }

      Row {
        id: spacesRow
        x: Math.round((parent.width - width) / 2)
        spacing: root.spacesSpacing
        opacity: root.frozenSpaces.toString() && !root.spacesUnfreezing ? 0 : 1

        Repeater {
          id: spaceItems
          // Por id: un cambio en los escritorios no rearma la barra entera.
          model: ScriptModel {
            values: root.opened ? root.spaces : []
            objectProp: "id"
          }

          delegate: Item {
            id: space
            required property var modelData
            required property int index
            // Los datos vigentes del escritorio (el modelo conserva el objeto
            // con el que se creó la entrada).
            readonly property var info: root.spaces.find(item => item.id === modelData.id) ?? modelData
            readonly property bool current: modelData.id === root.currentWorkspaceId
            readonly property bool dropTarget: (!!root.draggedWindow && root.dropTargetId === modelData.id)
              || (root.draggedSpaceId > 0 && root.spaceDropId === modelData.id && !root.spacesSettling)
            readonly property bool draggedSpace: root.draggedSpaceId === modelData.id

            // Lista para mostrarse: el fondo cargado y cada ventana capturada.
            function thumbnailReady() {
              if (info.isNew || root.spacesReveal <= 0) return true
              const background = thumbnailBackground.item
              if (root.backgroundSource.toString() && (!background || background.status !== Image.Ready)) return false
              for (let index = 0; index < miniWindows.count; index++) {
                const window = miniWindows.itemAt(index)
                if (window && window.visible && !window.captured) return false
              }
              return true
            }
            // Arrastrado, sigue al puntero por encima de los demás.
            z: draggedSpace ? 10 : 0
            // Mientras se arrastra otro, los del medio le abren paso.
            readonly property real reorderOffset: Spaces.reorderShift(index, root.draggedSpaceIndex, root.spaceDropIndex)
              * ((spaceItems.itemAt(root.draggedSpaceIndex)?.width ?? 0) + root.spacesSpacing)
            transform: Translate {
              x: space.draggedSpace ? root.spaceDragOffset : space.reorderOffset
              Behavior on x {
                enabled: root.spacesAnimated && (!space.draggedSpace || root.spacesSettling)
                NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic }
              }
            }
            readonly property real labelWidth: Math.min(spaceLabel.implicitWidth, spacesBar.thumbnailWidth) + 28
            readonly property var spaceWindows: info.isNew ? []
              : Hyprland.toplevels.values.filter(toplevel => toplevel.workspace?.id === space.modelData.id)
            width: labelWidth + Math.max(0, spacesBar.thumbnailWidth - labelWidth) * root.spacesReveal
            height: spacesBar.height

            // Clic va al escritorio (o agrega uno, en el "+"); arrastrarlo
            // sobre otro lo lleva a ese lugar.
            // Las posiciones van en coordenadas del panel, que no se mueve: el
            // escritorio arrastrado sí se mueve, y medir contra él haría que se
            // quede atrás del puntero.
            MouseArea {
              id: spacePointer
              property real pressX: 0
              property bool dragging: false
              property bool dragged: false
              anchors.fill: parent
              hoverEnabled: true
              preventStealing: true
              cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
              onPressed: mouse => {
                pressX = spacePointer.mapToItem(flyingLayer, mouse.x, mouse.y).x
                dragging = false
                dragged = false
              }
              onPositionChanged: mouse => {
                if (!pressed || space.info.isNew || root.spacesReveal < 1 || root.spacesSettling) return
                const point = spacePointer.mapToItem(flyingLayer, mouse.x, mouse.y)
                if (!dragging && Math.abs(point.x - pressX) > root.dragThreshold) {
                  dragging = true
                  root.draggedSpaceId = space.modelData.id
                }
                if (!dragging) return
                root.spaceDragOffset = point.x - pressX
                root.updateSpaceDrag(point)
              }
              onReleased: {
                dragged = dragging
                if (!dragging) return
                dragging = false
                root.endSpaceDrag()
              }
              onCanceled: {
                dragging = false
                root.draggedSpaceId = 0
                root.spaceDragOffset = 0
                root.spaceDropId = 0
              }
              onClicked: {
                if (dragged) return
                if (space.info.isNew) root.addSpace()
                else root.goToSpace(space.modelData.id)
              }
            }

            // El escritorio en miniatura: el fondo y sus ventanas en su lugar.
            Rectangle {
              id: thumbnail
              visible: root.spacesReveal > 0
              opacity: root.spacesReveal
              x: Math.round((parent.width - width) / 2)
              width: Math.round(spacesBar.thumbnailWidth * (0.6 + 0.4 * root.spacesReveal))
              height: Math.round(spacesBar.thumbnailHeight * (0.6 + 0.4 * root.spacesReveal))
              radius: 8
              color: space.info.isNew ? "#26313e" : "#141a22"
              // El borde va en frameBorder, por encima de las ventanas: una
              // maximizada no lo tapa.
              readonly property int frameWidth: space.dropTarget || space.current ? 3 : 1
              clip: true
              scale: space.dropTarget ? 1.06 : 1
              Behavior on scale {
                enabled: root.spacesAnimated
                NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic }
              }

              Loader {
                id: thumbnailBackground
                anchors { fill: parent; margins: thumbnail.frameWidth }
                active: !space.info.isNew
                sourceComponent: desktopBackground
              }

              Repeater {
                id: miniWindows
                // Por ventana: mover una no vuelve a capturar las demás.
                model: ScriptModel { values: root.spacesReveal > 0 ? space.spaceWindows : [] }
                delegate: Item {
                  id: miniWindow
                  required property var modelData
                  readonly property bool captured: miniCapture.hasContent
                  readonly property var area: root.geometryOf(modelData)
                  readonly property real ratio: thumbnail.width / spacesBar.screenWidth
                  // La que se arrastra, o la que se soltó hasta que Hyprland la
                  // mueve, no se ve en el escritorio de origen.
                  visible: !!area && modelData !== root.draggedWindow && modelData !== root.droppedWindow
                  x: (area?.x ?? 0) * ratio
                  y: (area?.y ?? 0) * ratio
                  width: (area?.width ?? 0) * ratio
                  height: (area?.height ?? 0) * ratio
                  z: (modelData.lastIpcObject?.floating ? 10000 : 0) - (modelData.lastIpcObject?.focusHistoryID ?? 0)

                  ScreencopyView {
                    id: miniCapture
                    anchors.fill: parent
                    captureSource: miniWindow.modelData.wayland ?? null
                    live: false
                    constraintSize: Qt.size(Math.max(1, miniWindow.width * 2), Math.max(1, miniWindow.height * 2))
                    // Si la barra se rearmó antes de capturar, esta miniatura ya
                    // no existe (root queda indefinido) y no hay nada que hacer.
                    Component.onCompleted: Qt.callLater(function() {
                      if (typeof root !== "undefined" && root.opened && miniCapture.captureSource) miniCapture.captureFrame()
                    })
                  }
                }
              }

              Rectangle {
                id: frameBorder
                anchors.fill: parent
                z: 20000
                radius: thumbnail.radius
                color: "transparent"
                border.color: space.dropTarget ? "#f3f6fa" : (space.current ? "#a3c8ed" : (spacePointer.containsMouse ? "#7d8b9c" : "#4a5869"))
                border.width: thumbnail.frameWidth
              }

              Text {
                visible: space.info.isNew
                anchors.centerIn: parent
                text: "+"
                color: "#c9d3de"
                font.pixelSize: 40
                textFormat: Text.PlainText
              }
            }

            // Quitar el escritorio, como la "x" de la Mac. Con uno solo no se puede.
            Rectangle {
              visible: !space.info.isNew && root.spacesReveal >= 1 && spacePointer.containsMouse || removePointer.containsMouse
              enabled: visible && root.spaces.filter(item => !item.isNew).length > 1
              opacity: enabled ? 1 : 0.4
              x: thumbnail.x - width / 3
              y: thumbnail.y - height / 3
              width: 22
              height: 22
              radius: 11
              color: removePointer.containsMouse ? "#d0534f" : "#2b3542"
              border.color: "#c9d3de"
              border.width: 1
              z: 2

              Text {
                anchors.centerIn: parent
                text: "x"
                color: "#f3f6fa"
                font.pixelSize: 13
                font.weight: Font.DemiBold
                textFormat: Text.PlainText
              }

              MouseArea {
                id: removePointer
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: root.removeSpace(space.modelData.id)
              }
            }

            // El nombre: solo, con la barra chica, o debajo de la miniatura.
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              y: (spacesBar.thumbnailHeight + spacesBar.thumbnailGap) * root.spacesReveal
              width: nameEditor.visible ? nameEditor.width + 16 : space.labelWidth
              height: spacesBar.labelHeight - 4
              border.color: nameEditor.visible ? "#a3c8ed" : "transparent"
              border.width: nameEditor.visible ? 1 : 0
              radius: height / 2
              color: space.dropTarget ? "#4a5869" : (space.current ? "#33445a" : (spacePointer.containsMouse ? "#2b3542" : "transparent"))

              Text {
                id: spaceLabel
                visible: !nameEditor.visible
                anchors.centerIn: parent
                text: Spaces.spaceName(space.info, root.spaceNames, strings.t("desktop.defaultName"))
                color: space.current ? "#f3f6fa" : "#c9d3de"
                font.pixelSize: 14
                font.weight: space.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                width: Math.min(implicitWidth, spacesBar.thumbnailWidth)
                textFormat: Text.PlainText
              }

              // Doble clic en el nombre lo edita; un clic va al escritorio,
              // después de esperar que no sea un doble clic.
              MouseArea {
                anchors.fill: parent
                enabled: !space.info.isNew && !nameEditor.visible
                cursorShape: Qt.PointingHandCursor
                onClicked: labelClick.restart()
                onDoubleClicked: {
                  labelClick.stop()
                  root.startRename(space.modelData.id)
                }
                Timer {
                  id: labelClick
                  interval: 250
                  onTriggered: root.goToSpace(space.modelData.id)
                }
              }

              TextInput {
                id: nameEditor
                visible: root.renamingSpaceId === space.modelData.id
                anchors.centerIn: parent
                width: Math.max(80, spacesBar.thumbnailWidth - 16)
                horizontalAlignment: TextInput.AlignHCenter
                color: "#f3f6fa"
                selectionColor: "#4f6f91"
                selectedTextColor: "#f3f6fa"
                font.pixelSize: 14
                maximumLength: 40
                onVisibleChanged: if (visible) {
                  text = root.spaceNames[space.modelData.id] ?? ""
                  forceActiveFocus()
                  selectAll()
                }
                Keys.onPressed: event => {
                  if (event.key === Qt.Key_Escape) {
                    root.renamingSpaceId = 0
                    event.accepted = true
                  }
                }
                onAccepted: root.finishRename(space.modelData.id, text)
                onActiveFocusChanged: if (!activeFocus && visible) root.finishRename(space.modelData.id, text)
              }
            }
          }
        }
      }
    }

    // Sin título, como en la Mac: solo marca el margen y el arranque de la
    // grilla, debajo de la barra de escritorios.
    Text {
      id: heading
      visible: false
      opacity: root.reveal
      x: 64
      y: root.mode === "grid" ? spacesBar.y + spacesBar.height + 20 : 48
      text: ""
      color: "#f3f6fa"
      font.pixelSize: 24
      font.weight: Font.DemiBold
      textFormat: Text.PlainText
    }

    // Modo single (Alt + `): una ventana a la vez, en su lugar. La miniatura y
    // el título aparecen con reveal; la ventana va aparte, en flyingLayer.
    Column {
      id: singleColumn
      visible: root.mode === "single"
      opacity: root.reveal
      anchors.centerIn: parent
      spacing: 18

      // El monitor en miniatura, con su misma proporción.
      Rectangle {
        id: singleMap
        readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
        readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
        readonly property real ratio: Math.min(panel.width * 0.82 / screenWidth, panel.height * 0.68 / screenHeight)
        width: screenWidth * ratio
        height: screenHeight * ratio
        radius: 10
        color: "#141a22"
        border.color: "#4a5869"
        border.width: 1
        clip: true

        Loader { id: singleBackground; anchors { fill: parent; margins: singleMap.border.width } sourceComponent: desktopBackground }

        Repeater {
          id: singleCards
          model: ScriptModel { values: root.opened ? root.windows : [] }

          // Lugar de la ventana en la miniatura: el destino de singleWindow, y
          // donde se hace clic para elegirla.
          delegate: Item {
            id: card
            required property var modelData
            required property int index
            readonly property var area: root.geometryOf(modelData)
            readonly property bool selected: index === root.currentIndex
            readonly property bool previewReady: preview.hasContent
            readonly property real fullWidth: Math.max(root.minimumWindowSide, (area?.width ?? singleMap.screenWidth / 2) * singleMap.ratio)
            readonly property real fullHeight: Math.max(root.minimumWindowSide, (area?.height ?? singleMap.screenHeight / 2) * singleMap.ratio)

            width: Math.min(fullWidth, singleMap.width)
            height: Math.min(fullHeight, singleMap.height)
            x: Math.max(0, Math.min(singleMap.width - width, area ? area.x * singleMap.ratio : (singleMap.width - width) / 2))
            y: Math.max(0, Math.min(singleMap.height - height, area ? area.y * singleMap.ratio : (singleMap.height - height) / 2))

            MouseArea {
              id: pointer
              anchors.fill: parent
              enabled: card.selected
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.select(card.modelData)
            }

            // La ventana en vuelo: con reveal 0 tapa justo a la ventana real y
            // con reveal 1 queda en la miniatura. Se ve solo la marcada; al
            // cambiar de ventana, la anterior se desvanece y la nueva aparece
            // con un leve zoom.
            Rectangle {
              id: singleWindow
              parent: flyingLayer
              visible: root.mode === "single" && opacity > 0
              readonly property real targetX: singleColumn.x + singleMap.x + card.x
              readonly property real targetY: singleColumn.y + singleMap.y + card.y
              readonly property real startX: card.area ? card.area.x : targetX
              readonly property real startY: card.area ? card.area.y : targetY
              readonly property real startWidth: card.area ? card.area.width : card.width
              readonly property real startHeight: card.area ? card.area.height : card.height
              readonly property int frameWidth: 3
              x: startX + (targetX - startX) * root.reveal
              y: startY + (targetY - startY) * root.reveal
              width: startWidth + (card.width - startWidth) * root.reveal
              height: startHeight + (card.height - startHeight) * root.reveal
              z: card.selected ? 2 : 1
              opacity: card.selected ? 1 : 0
              scale: card.selected ? 1 : root.singleSwitchScale
              Behavior on opacity { NumberAnimation { duration: Commons.Style.duration(root.singleSwitchDuration); easing.type: Easing.OutCubic } }
              Behavior on scale { NumberAnimation { duration: Commons.Style.duration(root.singleSwitchDuration); easing.type: Easing.OutCubic } }
              radius: 6 * root.reveal
              // Sin captura todavía deja ver la ventana real de abajo.
              color: preview.hasContent ? "transparent" : Qt.rgba(0.149, 0.192, 0.243, root.reveal)

              ScreencopyView {
                id: preview
                anchors { fill: parent; margins: singleWindow.frameWidth * root.reveal }
                captureSource: card.modelData.wayland ?? null
                live: false
                // Con la resolución de la ventana real, nítida al principio y al final.
                constraintSize: Qt.size(singleWindow.startWidth, singleWindow.startHeight)
                Component.onCompleted: Qt.callLater(function() {
                  if (root.opened && preview.captureSource) preview.captureFrame()
                })
              }

              Rectangle {
                anchors.fill: parent
                radius: parent.radius
                color: "transparent"
                opacity: root.reveal
                border.color: "#a3c8ed"
                border.width: singleWindow.frameWidth
              }
            }
          }
        }
      }

      // Título de la ventana marcada.
      Text {
        width: singleMap.width
        horizontalAlignment: Text.AlignHCenter
        text: root.windows[root.currentIndex]?.title ?? ""
        color: "#c9d3de"
        font.pixelSize: 16
        elide: Text.ElideRight
        textFormat: Text.PlainText
      }
    }

    // Modo grid (Alt + Tab): una tarjeta por ventana, del tamaño más grande que
    // entra (lib/layout.js). Cada tarjeta se ubica en su lugar y
    // se desliza hasta el nuevo cuando la grilla cambia: la ventana que se
    // arrastra a otro escritorio sale de la grilla al empezar a arrastrarla, y
    // las demás ocupan su espacio con una sola animación cada una.
    Item {
      id: cardGrid
      visible: root.mode === "grid"
      anchors.fill: parent
      opacity: root.switchProgress
      transform: Translate { x: root.incomingX }
      readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
      readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
      readonly property int gap: 24
      readonly property int labelHeight: 30
      readonly property int maximumCardWidth: 640
      readonly property real availableWidth: panel.width - 2 * heading.x
      readonly property real gridTop: heading.y + 12
      readonly property real availableHeight: panel.height - gridTop - heading.y
      // Ventanas fuera de la grilla: la que se arrastra y la que se soltó en
      // otro escritorio (hasta que Hyprland la mueve).
      readonly property var excludedWindows: [root.draggedWindow, root.droppedWindow].filter(window => !!window)
      readonly property var positions: Layout.slotPositions(root.windows, excludedWindows)
      readonly property int placedCount: positions.filter(position => position >= 0).length
      readonly property var size: Layout.gridSize(placedCount, { availableWidth, availableHeight, gap, labelHeight,
        maximumCardWidth, screenWidth, screenHeight })
      readonly property int columns: size.columns
      readonly property real cardWidth: size.width
      readonly property real cardHeight: size.height
      // Solo con la grilla abierta: al abrir y cerrar, las ventanas ya vuelan.
      readonly property bool relayoutAnimated: root.reveal >= 1 && !root.closing
      readonly property int relayoutMs: 320

      function slotAt(position) {
        return Layout.cardSlot(position, placedCount, size, { panelWidth: panel.width, top: gridTop, availableHeight, gap, labelHeight })
      }

      Repeater {
        id: windowCards
        // Por ventana: si una se va a otro escritorio, las demás no se rearman.
        model: ScriptModel { values: root.opened ? root.windows : [] }

        delegate: Column {
          id: card
          required property var modelData
          required property int index
          readonly property bool selected: index === root.currentIndex
          readonly property bool previewReady: preview.hasContent
          readonly property alias backgroundImage: cardBackground
          readonly property var area: root.geometryOf(modelData)
          // Lugar en la grilla, o -1 si la ventana está afuera (arrastrada o
          // soltada en otro escritorio): ahí conserva el último.
          readonly property int slotPosition: cardGrid.positions[index] ?? -1
          readonly property var targetSlot: slotPosition >= 0 ? cardGrid.slotAt(slotPosition) : null
          readonly property bool placed: slotPosition >= 0
          property real cardWidth: 1
          readonly property real cardHeight: cardWidth * cardGrid.screenHeight / cardGrid.screenWidth
          readonly property real ratio: cardWidth / cardGrid.screenWidth

          // Lee el lugar en el momento y no targetSlot: al sacar una ventana,
          // el tamaño nuevo de la grilla puede llegar antes que su lugar -1, y
          // la tarjeta saldría hacia el lugar viejo con el tamaño nuevo (en
          // diagonal, a otra fila).
          function applySlot() {
            const position = cardGrid.positions[index] ?? -1
            // Fuera de la grilla se queda quieta donde estaba.
            if (position < 0) return
            const slot = cardGrid.slotAt(position)
            x = slot.x
            y = slot.y
            cardWidth = slot.width
          }
          onTargetSlotChanged: applySlot()
          Component.onCompleted: applySlot()
          Behavior on x {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          Behavior on y {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          Behavior on cardWidth {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          readonly property var windowBox: [Math.round(windowFrame.x), Math.round(windowFrame.y),
            Math.round(windowFrame.width), Math.round(windowFrame.height)]
          spacing: 6
          // El monitor en miniatura y el título aparecen con la grilla; la
          // ventana va aparte, en flyingLayer. Fuera de la grilla (arrastrada
          // o soltada en otro escritorio) se desvanece.
          property real placedOpacity: placed ? 1 : 0
          Behavior on placedOpacity {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          opacity: placedOpacity * root.reveal
          // Al salir de la grilla se achica y se desvanece, como si se fuera al
          // fondo: la primera corriéndose a la derecha, la última a la izquierda
          // y una del medio (o la única) en su lugar.
          property int exitDirection: 0
          readonly property real exitProgress: 1 - placedOpacity
          readonly property real exitShift: 0.25
          readonly property real exitShrink: 0.4
          onPlacedChanged: if (!placed) exitDirection = Layout.exitDirection(index, root.windows.length)
          transform: [
            Scale {
              origin.x: card.width / 2
              origin.y: card.height / 2
              xScale: 1 - card.exitShrink * card.exitProgress
              yScale: 1 - card.exitShrink * card.exitProgress
            },
            Translate { x: card.exitDirection * card.exitShift * card.width * card.exitProgress }
          ]

          // El monitor en miniatura, con la ventana en su lugar.
          Rectangle {
            id: desktop
            width: card.cardWidth
            height: card.cardHeight
            radius: 8
            color: "#141a22"
            border.color: card.selected ? "#a3c8ed" : (pointer.containsMouse ? "#7d8b9c" : "#4a5869")
            border.width: card.selected ? 3 : 1
            clip: true

            Loader { id: cardBackground; anchors { fill: parent; margins: desktop.border.width } sourceComponent: desktopBackground }

            // Lugar de la ventana dentro de su tarjeta: el destino de flyingWindow.
            Item {
              id: windowFrame
              width: Math.min(desktop.width, Math.max(root.minimumWindowSide, (card.area?.width ?? cardGrid.screenWidth / 2) * card.ratio))
              height: Math.min(desktop.height, Math.max(root.minimumWindowSide, (card.area?.height ?? cardGrid.screenHeight / 2) * card.ratio))
              x: Math.max(0, Math.min(desktop.width - width, card.area ? card.area.x * card.ratio : (desktop.width - width) / 2))
              y: Math.max(0, Math.min(desktop.height - height, card.area ? card.area.y * card.ratio : (desktop.height - height) / 2))
            }

            // Clic elige la ventana; arrastrarla hasta un escritorio de la barra
            // la manda ahí.
            MouseArea {
              id: pointer
              property point pressPoint: Qt.point(0, 0)
              property bool dragging: false
              property bool dragged: false
              anchors.fill: parent
              hoverEnabled: true
              preventStealing: true
              cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
              onPressed: mouse => {
                pressPoint = Qt.point(mouse.x, mouse.y)
                dragging = false
                dragged = false
              }
              onPositionChanged: mouse => {
                if (!pressed || root.mode !== "grid") return
                if (!dragging && Math.hypot(mouse.x - pressPoint.x, mouse.y - pressPoint.y) > root.dragThreshold) {
                  dragging = true
                  const grab = pointer.mapToItem(windowFrame, pressPoint.x, pressPoint.y)
                  root.beginDrag(card.modelData, Qt.point(grab.x / Math.max(1, windowFrame.width), grab.y / Math.max(1, windowFrame.height)),
                    Qt.size(windowFrame.width, windowFrame.height))
                }
                if (dragging) root.updateDrag(pointer.mapToItem(flyingLayer, mouse.x, mouse.y))
              }
              onReleased: {
                dragged = dragging
                if (!dragging) return
                dragging = false
                root.endDrag()
              }
              onCanceled: {
                if (dragging) root.resetDrag()
                dragging = false
              }
              onClicked: if (!dragged) root.select(card.modelData)
            }
          }

          // La ventana en vuelo: con reveal 0 tapa justo a la ventana real y con
          // reveal 1 queda en windowFrame. Vive en flyingLayer, fuera de la
          // tarjeta, para no desvanecerse ni recortarse con ella.
          Rectangle {
            id: flyingWindow
            parent: flyingLayer
            visible: root.mode === "grid" && card.modelData !== root.droppedWindow
            readonly property real targetX: cardGrid.x + card.x + desktop.x + windowFrame.x
            readonly property real targetY: cardGrid.y + card.y + desktop.y + windowFrame.y
            readonly property real startX: card.area ? card.area.x : targetX
            readonly property real startY: card.area ? card.area.y : targetY
            readonly property real startWidth: card.area ? card.area.width : windowFrame.width
            readonly property real startHeight: card.area ? card.area.height : windowFrame.height
            readonly property int frameWidth: 2
            // Arrastrada, sigue al puntero desde el punto donde se la tomó.
            readonly property bool dragged: root.draggedWindow === card.modelData
            property real dragFactor: dragged ? root.dragScale : 1
            Behavior on dragFactor { NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic } }
            readonly property real dragWidth: root.dragSize.width * dragFactor
            readonly property real dragHeight: root.dragSize.height * dragFactor
            // Soltada fuera de un escritorio, vuelve deslizándose a su tarjeta.
            readonly property bool returning: root.returningWindow === card.modelData
            Behavior on x { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on y { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on width { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on height { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            x: dragged ? root.dragPoint.x - root.dragGrab.x * dragWidth : startX + (targetX - startX) * root.reveal
            y: dragged ? root.dragPoint.y - root.dragGrab.y * dragHeight : startY + (targetY - startY) * root.reveal
            width: dragged ? dragWidth : startWidth + (windowFrame.width - startWidth) * root.reveal
            height: dragged ? dragHeight : startHeight + (windowFrame.height - startHeight) * root.reveal
            // Apiladas como en pantalla (la enfocada más reciente arriba), y la
            // elegida por encima mientras vuelve a su lugar.
            z: dragged ? 2000 : (card.selected && root.closing ? 1000 : 500 - (card.modelData.lastIpcObject?.focusHistoryID ?? 0))
            // Sin lugar conocido no hay de dónde salir: aparece con la grilla.
            opacity: card.area ? 1 : root.reveal
            radius: 4 * root.reveal
            // Sin captura todavía deja ver la ventana real de abajo.
            color: preview.hasContent ? "transparent" : Qt.rgba(0.149, 0.192, 0.243, root.reveal)

            ScreencopyView {
              id: preview
              anchors { fill: parent; margins: flyingWindow.frameWidth * root.reveal }
              captureSource: card.modelData.wayland ?? null
              live: false
              // Con la resolución de la ventana real, para que se vea nítida en
              // su lugar al principio y al final de la transición.
              constraintSize: Qt.size(flyingWindow.startWidth, flyingWindow.startHeight)
              Component.onCompleted: Qt.callLater(function() {
                if (root.opened && preview.captureSource) preview.captureFrame()
              })
            }

            Rectangle {
              anchors.fill: parent
              radius: parent.radius
              color: "transparent"
              opacity: root.reveal
              border.color: card.selected ? "#a3c8ed" : (pointer.containsMouse ? "#c9d3de" : "#7d8b9c")
              border.width: flyingWindow.frameWidth
            }
          }

          Text {
            width: card.cardWidth
            height: cardGrid.labelHeight - card.spacing
            horizontalAlignment: Text.AlignHCenter
            text: card.modelData.title || card.modelData.lastIpcObject?.class || strings.t("window.untitled")
            color: card.selected ? "#f3f6fa" : "#aab6c3"
            font.pixelSize: 14
            font.weight: card.selected ? Font.DemiBold : Font.Normal
            elide: Text.ElideRight
            textFormat: Text.PlainText
          }
        }
      }
    }

    // Por encima de las tarjetas, las ventanas en vuelo de la grilla. No toma
    // el mouse: los clics llegan a las tarjetas de abajo.
    Item {
      id: flyingLayer
      anchors.fill: parent
      opacity: root.switchProgress
      transform: Translate { x: root.incomingX }
    }

    // Las ventanas del escritorio que se va, al cambiar con la vista abierta.
    Item {
      id: outgoingLayer
      anchors.fill: parent
      visible: root.switchProgress < 1 && root.outgoingCards != ""
      opacity: 1 - root.switchProgress
      transform: Translate { x: root.outgoingX }
      Image { anchors.fill: parent; source: root.outgoingCards; cache: false; smooth: false }
      Image { anchors.fill: parent; source: root.outgoingWindows; cache: false; smooth: false }
    }
  }
}
