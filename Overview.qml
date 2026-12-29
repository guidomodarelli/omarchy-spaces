import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Io
import qs.Commons as Commons
import "lib/spaces.js" as Spaces
import "lib/layout.mjs" as Layout
import "lib/switcher.js" as Switcher

// Super + Tab y el gesto hacia arriba abren la grilla de Mission Control.
// Alt + grave mantiene el escritorio visible y superpone una sola captura
// en su lugar real. El compositor conserva el foco hasta la confirmación.
//
// In grid, the Mission Control spaces bar is at the top: the space names,
// which grow into miniatures when the mouse nears the top edge, on a second
// three-finger swipe up, when dragging a window, or when opened with
// Ctrl + Super + Up arrow. Clicking a space goes to it; dropping a window on
// it sends the window there; the "+" adds a space, the "x" on each one
// removes it, dragging a space onto another moves it to that position and
// double-clicking the name renames it (workspace-desktops.lua, which stores
// the names in namesFile).
Item {
  id: root

  // Injected by omarchy-shell when the plugin loads.
  property string omarchyPath: ""
  property var shell: null
  property var manifest: null
  property var snapSession: null

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property bool opened: false
  readonly property bool gridOpen: opened && mode === "grid"
  property int stackRequest: 0
  property var stackingOrder: ({})
  onGridOpenChanged: refreshStack()
  onGridWorkspaceIdChanged: if (gridOpen) refreshStack()
  readonly property bool previewOpen: opened && mode === "single"
  readonly property var workspace: Hyprland.focusedMonitor?.activeWorkspace ?? Hyprland.focusedWorkspace
  property var targetScreen: null
  // El escritorio de salida queda detrás del zoom mientras Hyprland ya
  // muestra el destino. Al interrumpir, la grilla usa el escritorio real.
  readonly property int gridWorkspaceId: exitView.zooming ? exitView.departing : currentWorkspaceId
  // El id se lee del escritorio y no de gridWorkspaceId: al renumerarlo, las
  // ventanas avisan antes de que esa propiedad se recalcule y la lista quedaría
  // vacía un instante, con todas las tarjetas creadas de nuevo.
  readonly property var windows: Spaces.windowsForWorkspace(Hyprland.toplevels.values,
    exitView.zooming ? exitView.departing : workspace?.id ?? 0)
  readonly property var gridGroups: mode === "grid" && snapSession?.groups.length
    ? snapSession.groupsFor(windows, gridWorkspaceId) : []
  readonly property int choiceCount: windows.length + gridGroups.length
  readonly property int selectedGroup: currentIndex >= windows.length ? currentIndex - windows.length : -1
  onChoiceCountChanged: if (opened && currentIndex >= choiceCount) currentIndex = choiceCount - 1
  property real latestSerial: 0
  property real activeGesture: 0
  property real cancelledGesture: 0
  property int initialIndex: -1
  property int currentIndex: -1
  property var departingMembers: []
  readonly property bool groupPending: snapSession?.pending?.restoring ?? false
  property int originWorkspaceId: 0
  // El índice de una ventana solo tiene sentido dentro de su escritorio.
  onCurrentWorkspaceIdChanged: {
    if (currentWorkspaceId === switchDestination) switchDestination = 0
    if (previewOpen) dismiss()
    else if (opened && ownsKeyboard) currentIndex = -1
  }
  property string mode: "grid"
  // Where the opening came from: "keyboard" (Alt + `, with Alt
  // held), "touchpad" or "shortcut" (Ctrl + Super + Up arrow). Unless it is
  // "keyboard", the picker takes the keyboard for Escape, arrows and Enter.
  property string source: "keyboard"
  readonly property bool ownsKeyboard: source !== "keyboard"

  // Spaces bar: false shows only the names and true shows the miniatures.
  property bool spacesExpanded: false
  property real spacesReveal: spacesExpanded ? 1 : 0
  // Solo se anima con la vista abierta. Al abrir, open() la pliega de una para
  // que no se vea encogerse la barra que quedó desplegada la vez anterior.
  Behavior on spacesReveal { enabled: root.opened; NumberAnimation { duration: Commons.Style.duration(root.spacesDuration); easing.type: Easing.OutCubic } }
  readonly property int spacesDuration: 340
  // Upward swipe with the grid already open: enlarges the bar.
  property bool spacesSwipe: false
  readonly property var monitorName: Hyprland.focusedMonitor?.name ?? ""
  readonly property int currentWorkspaceId: workspace?.id ?? 0
  readonly property var spaces: Spaces.spacesFor(Hyprland.workspaces.values.map(item => ({ id: item.id, monitor: item.monitor?.name ?? "" })),
    targetScreen?.name ?? monitorName, currentWorkspaceId, Spaces.desktopCapacity(Hyprland.monitors.values.length),
    monitorBlocks[targetScreen?.name ?? monitorName] ?? -1)
  // Block Omarchy assigned to each monitor (connector -> block), the same one
  // hypr/range.lua uses, so a visiting desktop never moves the bar's range.
  property var monitorBlocks: ({})
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.monitorBlocks = Spaces.monitorBlocks(text())
    onLoadFailed: root.monitorBlocks = ({})
  }

  // Window being dragged toward a space, where the pointer is (in the panel),
  // which point of the window it was grabbed by (0 to 1) and the bar space
  // under it (0 if none).
  property var draggedWindow: null
  property point dragPoint: Qt.point(0, 0)
  property point dragGrab: Qt.point(0.5, 0.5)
  // Size of the window when the drag started: its card leaves the grid and
  // stops being the reference.
  property size dragSize: Qt.size(1, 1)
  // Window returning to its card after being dropped outside a space.
  property var returningWindow: null
  property int dropTargetId: 0
  // Window dropped on another space: hidden until Hyprland takes it out of
  // this one, so it does not flash back to its card.
  property var droppedWindow: null
  onWindowsChanged: {
    if (previewOpen && markedWindow && !windows.includes(markedWindow)
        && (markedWindow !== closedWindow || !windows.length)) dismiss()
    if (droppedWindow && !windows.includes(droppedWindow)) droppedWindow = null
    // Every removal keeps the mark on the window marked last, even when
    // several closes overlap and finish in another order.
    if ((closedWindow && !windows.includes(closedWindow))
        || (markedWindow && currentIndex >= 0 && windows.indexOf(markedWindow) !== currentIndex)) keepMarkAfterClose()
  }
  // Window closed from its card's button, until Hyprland removes it.
  property var closedWindow: null
  // The marked window itself, not its index: when a closed window leaves the
  // list, the mark stays on it. It follows every later navigation.
  property var markedWindow: null
  onCurrentIndexChanged: markedWindow = windows[currentIndex] ?? null
  // Steps of the keyboard gesture in progress (Alt + ` held), so that it
  // continues from the marked window after a close.
  property int gestureSteps: 0
  // Un solo Tab alterna la grilla. Varios con Super sostenido confirman
  // la selección al soltarlo, incluso si la grilla ya estaba abierta.
  property bool gestureStartedInGrid: false
  property int gesturePresses: 0
  // Minimum movement, in pixels, for pressing a card to count as a drag.
  readonly property int dragThreshold: 8
  // Over the spaces bar the window shrinks, as on the Mac: once on entering
  // it, gaps between spaces included, so crossing them does not make it jump.
  property bool dragOverBar: false
  readonly property real dragScale: dragOverBar ? 0.45 : 0.85

  // Bar space being dragged to reorder it, how far it moved from where it was
  // grabbed and the space whose place it will take.
  property int draggedSpaceId: 0
  property real spaceDragOffset: 0
  property int spaceDropId: 0
  readonly property int draggedSpaceIndex: spaces.findIndex(item => item.id === draggedSpaceId)
  readonly property int spaceDropIndex: spaces.findIndex(item => item.id === spaceDropId)
  readonly property int spacesSpacing: 18
  // Space left free at each end of the spaces bar.
  readonly property int spacesMargin: 24
  onSpacesChanged: barMotion.spacesUpdated()

  DesktopBarMotion {
    id: barMotion
    removalDuration: Commons.Style.duration(200)
    slideDuration: Commons.Style.duration(170)
    fadeDuration: Commons.Style.duration(120)
    thumbnailsReady: root.spacesReady
    onResetDrag: root.resetSpaceDrag()
    onRemoveRequested: workspaceId => root.applyDesktopChange(Spaces.removeDesktopCommand(workspaceId))
    onReorderRequested: command => root.applyDesktopChange(command)
    onSnapshotRequested: request => {
      if (!spacesRow.grabToImage(result => barMotion.commitReorder(request, result.url)))
        barMotion.commitReorder(request, "")
    }
  }

  // Space whose name is being edited (0 if none).
  property int renamingSpaceId: 0
  // Custom space names (id -> name), from workspace-desktops.lua.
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

  // When going to another space the picker fades out instead of returning the
  // windows to their place, which is no longer the one being shown.
  readonly property real fade: exitView.fade

  // Progress of the grid transition: 0 leaves each window at its real place on
  // screen and 1 at its card. With the touchpad it follows the finger.
  property real reveal: 0
  // The grid goes back to 0 before closing.
  property bool closing: false
  property string swipeDirection: ""
  property real swipeOrigin: 0
  readonly property bool swipeClosing: swipeDirection === "down"
  // Duration of the grid transition, in milliseconds.
  readonly property int revealDuration: 460
  // Tramo de reveal en el que el fondo termina de tapar las ventanas reales.
  readonly property real coverReveal: 0.06
  // Minimum finger travel for the grid to stay open (or close) on release;
  // below it, it goes back to how it was.
  readonly property real swipeCommitProgress: 0.25
  // Must match swipe_event in workspace-overview.lua.
  readonly property string swipeEventName: "omarchy-spaces-overview"

  // Current Omarchy desktop background: a link that Omarchy changes when
  // another background or theme is chosen. It is resolved when the picker
  // opens so the current background is always shown behind the windows.
  readonly property string backgroundLink: Quickshell.env("HOME") + "/.local/state/omarchy/current/background"
  // Extensions of animated backgrounds, which Image cannot draw: with them
  // the plain color remains.
  readonly property var videoExtensions: ["mp4", "webm", "mkv", "mov", "avi", "m4v"]
  property string backgroundPath: ""
  readonly property url backgroundSource: backgroundPath ? "file://" + backgroundPath.split("/").map(encodeURIComponent).join("/") : ""
  // A single decode size for all the miniatures, so they share the same image
  // in the Qt cache instead of decoding one per card.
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

  function refreshStack() {
    stackRequest++
    stackingOrder = ({})
    if (gridOpen && gridWorkspaceId > 0)
      Hyprland.dispatch("function() omarchy_spaces_overview_stack(" + gridWorkspaceId + "," + stackRequest + ") end")
  }

  /**
   * Opens the picker, or resumes one that was closing. With animate, the grid
   * starts with the windows in their place and unfolds by itself; without it,
   * reveal stays wherever the finger left it.
   */
  function open(animate) {
    if (!opened || closing) originWorkspaceId = pendingWorkspace.running ? pendingWorkspace.workspaceId : currentWorkspaceId
    if (opened) {
      if (closing) {
        Hyprland.refreshToplevels()
        refreshStack()
        closing = false
        if (animate) animateReveal(1)
      }
      return
    }
    if (mode === "grid") {
      Hyprland.refreshMonitors()
      Hyprland.refreshWorkspaces()
      refreshBackground()
    }
    Hyprland.refreshToplevels()
    const monitor = Hyprland.focusedMonitor
    targetScreen = Quickshell.screens.find(screen => monitor && screen.name === monitor.name)
      || Quickshell.screens[0]
    revealAnimation.stop()
    closing = false
    reveal = mode === "single" ? 1 : 0
    spacesExpanded = false
    resetDrag()
    opened = !!targetScreen
    if (opened && animate && mode === "grid") animateReveal(1)
  }

  function animateReveal(target) {
    revealAnimation.stop()
    revealAnimation.to = target
    // A partial stretch (the finger let go midway) takes proportionally less.
    revealAnimation.duration = Commons.Style.duration(Math.max(180, revealDuration * Math.abs(target - reveal)))
    revealAnimation.start()
  }

  // La grilla vuelve a su posición. La vista previa resuelve su propio zoom.
  function close(confirmed = []) {
    if (!opened) return
    takeControl()
    if (mode === "single" || reveal <= 0) {
      reveal = 0
      revealAnimation.stop()
      closing = false
      opened = false
      return
    }
    departingMembers = confirmed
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

  /**
   * Closes a window from the grid without choosing it or leaving the view.
   * The app may ask first (unsaved changes): until Hyprland removes it, its
   * card stays, with its button, so a cancelled close can be retried.
   */
  function closeWindow(window) {
    const command = Spaces.closeWindowCommand(window?.address)
    if (!command) {
      console.warn("workspace-overview: could not close window " + String(window?.address ?? "") + ": invalid address")
      return
    }
    // Like any other click in the grid: a pending action (a desktop name
    // clicked just before) must not leave the grid after this close.
    root.takeControl()
    root.closedWindow = window
    Hyprland.dispatch(command)
  }

  /**
   * Alt + Tab cancela el foco anterior. Tanto la grilla como el selector de
   * zonas retienen el teclado hasta que se oculte su capa. SnapSession cierra
   * el selector al recibir este mismo evento.
   *
   * @param {string} address Destino diferido, vacío si Hyprland ya lo enfocó.
   */
  function yieldFocus(address) {
    pendingFocus.stop()
    if (root.previewOpen) {
      root.dismiss()
      return
    }
    const hex = String(address || "").replace(/^0x/, "")
    if (!/^[0-9a-f]+$/i.test(hex)) return
    if (exitView.active) {
      // Leaving toward a desktop (goToSpace): the newer choice wins. The zoom
      // stops drawing over the chosen window and the desktop is no longer
      // insisted on, so it does not take the focus back.
      pendingWorkspace.stop()
      exitView.cancel()
      root.opened = false
      root.closing = false
      root.reveal = 0
    } else if (root.opened && !root.closing) root.dismiss([hex])
    // Several Tabs while it is still closing keep only the latest window.
    pendingFocus.start(hex)
  }

  // The closed window left the list: the mark stays on the window marked
  // last, or on the one that took the closed one's place.
  function keepMarkAfterClose() {
    const count = root.windows.length
    let index = root.markedWindow ? root.windows.indexOf(root.markedWindow) : -1
    if (index < 0 && root.currentIndex >= 0) index = count ? Math.min(root.currentIndex, count - 1) : -1
    root.currentIndex = index
    root.markedWindow = root.windows[index] ?? null
    root.initialIndex = index - root.gestureSteps
    root.closedWindow = null
  }

  function focusSelection(address) {
    if (!opened || closing) pendingFocus.start(address)
  }

  function selectGroup(group) {
    if (!group || !gridOpen) return
    beginGridInput()
    releaseGesture()
    snapSession.restore(group, targetScreen, currentWorkspaceId)
  }

  function selectAt(index) {
    if (index < 0 || index >= choiceCount) return
    if (index < windows.length) select(windows[index])
    else selectGroup(gridGroups[index - windows.length])
  }

  // Mantener la grilla delante hasta que Hyprland confirme todo el grupo.
  // Durante la salida el orden de las miniaturas debe coincidir con el real.
  function finishGroup(members) {
    if (!gridOpen) return
    currentIndex = -1
    close(members.map(member => member.address))
  }

  function select(window) {
    if (!window || !root.windows.includes(window)) return
    const address = String(window.address || "").replace(/^0x/, "")
    if (!/^[0-9a-f]+$/i.test(address)) return
    // Durante la confirmación la capa conserva la última ventana visible.
    root.currentIndex = root.windows.indexOf(window)
    if (root.mode === "single") {
      if (!root.previewOpen || root.closing) return
      root.cancelledGesture = root.activeGesture
      root.closing = true
      previewTimeout.restart()
      Hyprland.dispatch('function() omarchy_spaces_finish_preview(' + root.activeGesture
        + ', "0x' + address + '", ' + root.originWorkspaceId + ') end')
      return
    }
    // The keyboard is released first (dismiss goes to closing): while the
    // layer holds it exclusively, Hyprland ignores any focus change.
    root.dismiss([address])
    pendingFocus.start(address)
  }

  // Si se recarga la configuración en plena confirmación, liberar la
  // pantalla sin volver a cambiar el foco.
  Timer {
    id: previewTimeout
    interval: 500
    onTriggered: {
      console.warn("Spaces: Hyprland no confirmó la selección " + root.activeGesture)
      root.close()
    }
  }

  /**
   * Focuses the chosen window as soon as Hyprland accepts it: the layer
   * releases the keyboard on its next commit, not immediately, so it retries
   * every interval until the window is active or the attempts run out.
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
        console.warn("workspace-overview: Hyprland did not focus window 0x" + address + " after " + attempts + " attempts")
        stop()
        return
      }
      attempts++
      Hyprland.dispatch('hl.dsp.focus({ window = "address:0x' + address + '" })')
      Hyprland.dispatch('hl.dsp.window.bring_to_top()')
    }
  }

  // Closing with the mouse also leaves the picker submap: Hyprland does not
  // fire the modifier-release shortcut after a click, and without this the next
  // Alt + ` would follow the already cancelled gesture.
  function dismiss(confirmed = []) {
    releaseGesture()
    close(confirmed)
  }

  // Al cancelar por teclado Hyprland ya salió del submapa. Otro reset
  // podría interrumpir el siguiente gesto antes de que llegue a esta vista.
  function cancelSelection() {
    if (!opened || closing) return
    cancelledGesture = activeGesture
    if (previewOpen || originWorkspaceId === currentWorkspaceId) {
      close()
      return
    }
    // Evitar recrear un escritorio eliminado durante la navegación.
    const originExists = spaces.some(space => !space.isNew && space.id === originWorkspaceId)
    goToSpace(originExists ? originWorkspaceId : currentWorkspaceId)
  }

  function releaseGesture() {
    if (cancelledGesture === activeGesture) return
    cancelledGesture = activeGesture
    if (mode === "single") Hyprland.dispatch("function() omarchy_spaces_finish_preview(" + activeGesture + ") end")
    else Hyprland.dispatch("function() omarchy_spaces_finish_grid(" + activeGesture + ") end")
  }

  function activeWindowIndex() {
    return windows.findIndex(window => window === Hyprland.activeToplevel || window.activated)
  }

  /**
   * Three fingers on the touchpad (workspace-overview.lua). direction "up"
   * opens the grid following the finger and "down" closes it; progress is the
   * finger travel in that direction, from 0 to 1. On release, the grid
   * finishes opening or closing if the finger passed swipeCommitProgress, and
   * otherwise goes back.
   */
  function handleSwipe(direction, phase, progress) {
    if (phase === "start") {
      if (direction !== "up" && direction !== "down") return
      if (direction === "down" && (!opened || mode !== "grid")) return
      if (previewOpen) dismiss()
      const expand = direction === "up" && opened && !closing && mode === "grid" && ownsKeyboard
      if (opened && !ownsKeyboard) {
        releaseGesture()
        source = "touchpad"
      }
      takeControl()
      swipeDirection = direction
      spacesSwipe = expand
      if (expand) {
        if (reveal < 1) animateReveal(1)
        return
      }
      revealAnimation.stop()
      if (!swipeClosing) {
        mode = "grid"
        source = "touchpad"
        open(false)
        currentIndex = activeWindowIndex()
      } else {
        closing = false
      }
      swipeOrigin = reveal
    }
    if (direction !== swipeDirection) return
    const committed = phase === "finish" && progress >= swipeCommitProgress
    if (phase === "start" || phase === "update") {
      if (!spacesSwipe && opened) reveal = swipeOrigin + ((swipeClosing ? 0 : 1) - swipeOrigin) * progress
      return
    }
    const keepOpen = swipeClosing ? !committed : committed
    // Al bajar después de navegar, Hyprland puede devolver el foco a la
    // ventana de origen al soltar el teclado. Conservar el destino visible.
    const destination = swipeClosing && committed && currentWorkspaceId !== originWorkspaceId
      ? currentWorkspaceId : 0
    swipeDirection = ""
    if (!opened) return
    if (spacesSwipe) {
      if (committed) spacesExpanded = true
    } else if (keepOpen) animateReveal(1)
    else {
      close()
      if (destination > 0) pendingWorkspace.start(destination)
    }
  }

  /**
   * Ctrl + Super + Up arrow: opens the grid with the spaces bar already
   * enlarged, or closes it if open, like Ctrl + Up arrow on the Mac.
   */
  function toggleMissionControl() {
    if (previewOpen) dismiss()
    else if (opened && !closing) {
      dismiss()
      return
    }
    takeControl()
    mode = "grid"
    source = "shortcut"
    open(true)
    currentIndex = activeWindowIndex()
    spacesExpanded = true
  }

  function resetDrag() {
    draggedWindow = null
    dropTargetId = 0
    dragOverBar = false
    resetSpaceDrag()
    renamingSpaceId = 0
  }

  function resetSpaceDrag() {
    draggedSpaceId = 0
    spaceDragOffset = 0
    spaceDropId = 0
  }

  function beginDrag(window, grab, frameSize) {
    dragSize = frameSize
    returningWindow = null
    draggedWindow = window
    dragGrab = Qt.point(Math.max(0, Math.min(1, grab.x)), Math.max(0, Math.min(1, grab.y)))
    spacesExpanded = true
  }

  // Place of each bar space, in panel coordinates.
  function spaceBoxes() {
    const boxes = []
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (!item) continue
      // Place in the row, without the drag offset: this way the target does not
      // change while the spaces make way.
      const corner = spacesRow.mapToItem(horizontalSwitch.windowLayer, item.x, item.y)
      boxes.push({ id: item.modelData.id, x: corner.x, y: corner.y, width: item.width, height: item.height })
    }
    return boxes
  }

  function updateDrag(point) {
    dragPoint = point
    const boxes = spaceBoxes()
    dropTargetId = Spaces.spaceAt(boxes, point.x, point.y)
    dragOverBar = Spaces.overSpacesBar(boxes, point.x, point.y)
  }

  /**
   * Drops the dragged window: over another space it sends it there without
   * following it; over the "+", to a new space. Otherwise it returns to its
   * card.
   */
  function endDrag() {
    const window = draggedWindow
    const space = spaces.find(item => item.id === dropTargetId)
    if (!window || !space || space.id === currentWorkspaceId) {
      // Returns to the grid: the others make room for it and it slides to its own.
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
      console.warn("workspace-overview: could not move window " + window.address + " to space " + space.id)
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

  // If Hyprland does not move it, the dropped window becomes visible again.
  Timer {
    id: droppedTimer
    interval: 800
    onTriggered: root.droppedWindow = null
  }

  // The "+" adds an empty space at the end, without going to it, as on the Mac:
  // the new space slides in from the right (addedSpaceId) and a new "+"
  // follows it.
  function addSpace() {
    const plus = spaces.find(item => item.isNew)
    addedSpaceId = plus ? plus.id : 0
    addedSpaceTimer.restart()
    Hyprland.dispatch(Spaces.addDesktopCommand(targetScreen?.name ?? monitorName, ""))
    Hyprland.refreshWorkspaces()
  }

  // Space just added, which slides in from the right, and how long the slide
  // takes. The id is forgotten after a while in case Hyprland does not add it.
  property int addedSpaceId: 0
  readonly property int spaceEnterMs: 600
  Timer {
    id: addedSpaceTimer
    interval: 1500
    onTriggered: root.addedSpaceId = 0
  }

  function startRemovingSpace(workspaceId) {
    if (barMotion.removingId === workspaceId || !Spaces.removeDesktopCommand(workspaceId)) return
    beginGridInput()
    barMotion.remove(workspaceId)
  }

  /**
   * Drops a dragged space: if it ended up over another, it slides to that
   * place and Hyprland reorders it; otherwise it returns to its own.
   */
  function endSpaceDrag() {
    const command = Spaces.moveDesktopCommand(draggedSpaceId, spaceDropId)
    if (!command) {
      resetSpaceDrag()
      return
    }
    const from = spaceItems.itemAt(draggedSpaceIndex)
    const to = spaceItems.itemAt(spaceDropIndex)
    if (from && to) spaceDragOffset = to.x - from.x + (spaceDropIndex > draggedSpaceIndex ? to.width - from.width : 0)
    barMotion.reorder(command)
  }

  function spacesReady() {
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (item && !item.thumbnailReady()) return false
    }
    return true
  }

  // Un clic en el nombre espera al posible doble clic. Si se inicia otra
  // acción no debe navegar después hacia un escritorio que ya se dejó.
  Timer {
    id: labelClick
    interval: 250
    property int workspaceId: 0
    onTriggered: if (root.opened && !root.closing && root.spaces.some(space => space.id === workspaceId && !space.isNew))
      root.goToSpace(workspaceId)
  }

  function startRename(workspaceId) {
    beginGridInput()
    // To type the name the picker needs the keyboard.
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
    // The dragged one is under the pointer: count the one below it.
    const target = Spaces.spaceAt(spaceBoxes().filter(box => box.id !== draggedSpaceId), point.x, point.y)
    const space = spaces.find(item => item.id === target)
    spaceDropId = space && !space.isNew && target !== draggedSpaceId ? target : 0
  }

  function applyDesktopChange(command) {
    if (!command) return
    Hyprland.dispatch(command)
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  function interruptBar() {
    labelClick.stop()
    barMotion.interrupt()
    if (addedSpaceId) {
      addedSpaceTimer.stop()
      addedSpaceId = 0
      for (let index = 0; index < spaceItems.count; ++index) spaceItems.itemAt(index)?.finishEntry()
    }
  }

  function beginGridInput() {
    takeControl()
    if (closing) open(true)
  }

  // Al reabrir la grilla se retira el zoom, incluso durante la espera de
  // Hyprland o el fundido. El destino del clic ya se pidió y se conserva.
  function takeControl() {
    previewTimeout.stop()
    horizontalSwitch.cancel()
    interruptInput()
  }

  function interruptInput() {
    departingMembers = []
    if (groupPending) snapSession.cancel()
    if (swipeDirection && opened && !closing && reveal < 1) animateReveal(1)
    swipeDirection = ""
    pendingFocus.stop()
    returnTimer.stop()
    returningWindow = null
    interruptBar()
    if (exitView.active) {
      reveal = exitView.zooming ? 1 - exitView.progress : 0
      exitView.cancel()
    }
  }

  // El desplazamiento horizontal ya tiene un destino. La salida anterior
  // no debe taparlo ni volver a enfocar su propio escritorio.
  function interruptForSlide() {
    interruptForOverlay(closing)
  }

  // El selector toma el teclado incluso si la grilla recién empieza a entrar.
  function interruptForSnap() {
    interruptForOverlay(true)
  }

  function interruptForMenu() {
    const target = pendingWorkspace.running ? pendingWorkspace.workspaceId : switchDestination
    const needsDispatch = pendingWorkspace.running && pendingWorkspace.attempts === 0 && target !== currentWorkspaceId
    interruptForOverlay(true)
    // El clic ya se confirmó. Si todavía no llegó el primer cuadro, enviarlo
    // al retirar la grilla, sin dejar reintentos que se impongan sobre Inicio.
    if (needsDispatch) Hyprland.dispatch(Spaces.focusWorkspaceCommand(target))
    return target
  }

  function interruptForOverlay(retireView) {
    pendingFocus.stop()
    pendingWorkspace.stop()
    if (!opened || !retireView) return
    if (!closing) releaseGesture()
    takeControl()
    revealAnimation.stop()
    opened = false
    closing = false
    reveal = 0
  }

  function goToSpace(workspaceId) {
    if (!(workspaceId > 0) || workspaceId === barMotion.removingId) return
    takeControl()
    releaseGesture()
    closing = true
    revealAnimation.stop()
    exitView.start(currentWorkspaceId, workspaceId, spaceThumbnailRect(workspaceId))
    pendingWorkspace.start(workspaceId)
  }

  WorkspaceExit {
    id: exitView
    zoomDuration: Commons.Style.duration(420)
    settleDuration: Commons.Style.duration(220)
    fadeDuration: Commons.Style.duration(180)
    onFinished: {
      root.opened = false
      root.closing = false
      root.reveal = 0
    }
  }

  readonly property int zoomWorkspaceId: exitView.zooming ? exitView.destination : 0
  readonly property rect zoomFrom: exitView.thumbnail
  readonly property real zoomProgress: exitView.progress

  /** Place of a space's miniature in the panel, or null if it is not shown. */
  function spaceThumbnailRect(workspaceId) {
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (!item || item.modelData.id !== workspaceId || !item.thumbnailItem?.visible) continue
      const thumbnail = item.thumbnailItem
      if (thumbnail.width <= 0 || thumbnail.height <= 0) return null
      const corner = thumbnail.mapToItem(zoomLayer, 0, 0)
      return Qt.rect(corner.x, corner.y, thumbnail.width * thumbnail.growth, thumbnail.height * thumbnail.growth)
    }
    return null
  }

  Timer {
    id: pendingWorkspace
    property int workspaceId: 0
    property int attempts: 0
    readonly property int maximumAttempts: 20
    interval: 25
    repeat: true
    // El primer intento va después del cuadro que suelta el teclado.
    // Enviarlo al pulsar produce un cambio transitorio destino → origen.
    triggeredOnStart: false

    function start(target) {
      workspaceId = target
      attempts = 0
      restart()
    }

    onTriggered: {
      // Mientras el panel suelta el teclado, Hyprland puede anunciar el
      // destino y volver al origen en el mismo cuadro. Confirmar al siguiente.
      if (attempts > 0 && root.currentWorkspaceId === workspaceId) {
        stop()
        exitView.arrived(workspaceId)
        return
      }
      if (attempts >= maximumAttempts) {
        console.warn("workspace-overview: Hyprland did not show space " + workspaceId + " after " + attempts + " attempts")
        stop()
        exitView.arrived(workspaceId)
        return
      }
      attempts++
      Hyprland.dispatch(Spaces.focusWorkspaceCommand(workspaceId))
    }
  }

  // Space switch with the view open (workspace-swipe.lua): as in Mission
  // Control, the view does not close; the windows of the outgoing space slide
  // off to one side (a snapshot) and those of the new one come in from the
  // other.
  readonly property string switcherEventName: "omarchy-spaces-switcher"
  readonly property string desktopIdEventName: "omarchy-spaces-desktop-id"
  readonly property string overviewSwitchEventName: "omarchy-spaces-overview-switch"
  readonly property string swipeDoneFunction: "omarchy_spaces_slide_done"
  readonly property string overviewVisibleGlobal: "omarchy_spaces_overview_visible"
  readonly property bool handlesSwitches: gridOpen && !closing
  // El cambio se confirma al completar o interrumpir la captura. El evento de
  // Hyprland puede llegar después de que otro panel ya haya tomado el teclado.
  property int switchDestination: 0
  onOpenedChanged: if (!opened) switchDestination = 0
  onHandlesSwitchesChanged: Hyprland.dispatch("function() " + overviewVisibleGlobal + " = " + handlesSwitches + " end")
  readonly property int switchMs: 320

  function finishSwitch(token) {
    Hyprland.dispatch("function() " + swipeDoneFunction + "(" + token + ") end")
  }

  function beginSwitch(token, fromId, toId) {
    if (closing) interruptForSlide()
    switchDestination = toId
    interruptInput()
    pendingWorkspace.stop()
    if (!handlesSwitches || reveal < 1) {
      horizontalSwitch.cancel()
      finishSwitch(token)
      return
    }
    resetDrag()
    horizontalSwitch.begin(token, toId > fromId ? 1 : -1)
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom") return
      const parts = String(event.data).split(" ")
      if (parts[0] === root.desktopIdEventName && parts.length === 3) {
        const previous = Number(parts[1])
        const current = Number(parts[2])
        if (root.opened && root.originWorkspaceId === previous) root.originWorkspaceId = current
        // Un cierre anterior puede renumerar el próximo destino en pleno gesto.
        barMotion.renumber(previous, current)
        if (pendingWorkspace.running && pendingWorkspace.workspaceId === previous) {
          if (current > 0) pendingWorkspace.workspaceId = current
          else pendingWorkspace.stop()
        }
        if (exitView.destination === previous) {
          if (current > 0) exitView.destination = current
          else exitView.finish()
        }
        if (exitView.departing === previous) exitView.departing = current
        return
      }
      if (parts[0] === root.switcherEventName) {
        if (parts[1] === "mission-control") root.toggleMissionControl()
        else if (parts[1] === "cancel" && Number(parts[2]) === root.activeGesture
            && root.activeGesture !== root.cancelledGesture) root.cancelSelection()
        else if (parts[1] === "picked" && root.previewOpen && previewTimeout.running
            && Number(parts[2]) === root.activeGesture) {
          previewTimeout.stop()
          singlePanel.finish()
        } else if (parts[1] === "focus-elsewhere") root.yieldFocus(parts[2] ?? "")
        else if (parts[1] === "gesture" && parts.length >= 7)
          root.handleGesture(Number(parts[2]), Number(parts[3]), Number(parts[4]), parts[5] === "true", parts[6], parts.slice(7))
        return
      }
      if (parts[0] === root.overviewSwitchEventName && parts.length >= 4) {
        root.beginSwitch(Number(parts[1]), Number(parts[2]), Number(parts[3]))
        return
      }
      if (parts[0] === root.swipeEventName && parts[1] === "stack") {
        if (!root.gridOpen || Number(parts[2]) !== root.stackRequest) return
        const order = {}
        for (let index = 3; index < parts.length; index++) order[parts[index].replace(/^0x/, "")] = index
        root.stackingOrder = order
        return
      }
      if (parts[0] !== root.swipeEventName || parts.length < 4) return
      const progress = Number(parts[3])
      root.handleSwipe(parts[1], parts[2], isNaN(progress) ? 0 : Math.max(0, Math.min(1, progress)))
    }
  }

  // Opened from the touchpad there is no modifier to release: the keyboard picks.
  function moveSelection(offset) {
    beginGridInput()
    const count = choiceCount
    if (!count) return
    currentIndex = ((Math.max(0, currentIndex) + offset) % count + count) % count
  }

  /**
   * Geometry of a window relative to the monitor, in logical pixels, from
   * `at` and `size` of `hyprctl clients`. Returns null if Hyprland has not
   * reported it yet.
   */
  function geometryOf(window) {
    const details = window?.lastIpcObject
    const position = details?.at
    const size = details?.size
    if (!targetScreen || !position || !size) return null
    return { x: position[0] - targetScreen.x, y: position[1] - targetScreen.y, width: size[0], height: size[1] }
  }

  // Cada pulsación cambia la marca. La liberación del modificador confirma
  // la última ventana sin enfocar las que se recorrieron por el camino.
  function handleGesture(serial, identifier, steps, finish, mode, decoration) {
      if (serial <= root.latestSerial || identifier === root.cancelledGesture) return
      root.latestSerial = serial
      root.gestureSteps = steps
      // Registrar el estado antes de interrumpir una restauración de grupo.
      // En ese caso el atajo recupera la grilla, igual que durante la salida.
      if (identifier !== root.activeGesture)
        root.gestureStartedInGrid = root.handlesSwitches && root.ownsKeyboard && !root.groupPending
      root.takeControl()
      if (identifier !== root.activeGesture) {
        root.activeGesture = identifier
        // Al cambiar de modo conservamos la marca y retiramos inmediatamente
        // la capa anterior, aunque la grilla esté en plena animación.
        const reuse = root.opened && !root.closing && root.currentIndex >= 0
        root.source = "keyboard"
        const nextMode = mode === "single" ? "single" : "grid"
        if (nextMode === "single" && singlePanel.returning) {
          singlePanel.resume()
        } else if (root.mode !== nextMode || (root.closing && root.mode === "single")) {
          revealAnimation.stop()
          root.opened = false
          root.closing = false
          root.reveal = 0
          root.mode = nextMode
        }
        root.initialIndex = reuse && root.currentIndex < root.choiceCount ? root.currentIndex : root.activeWindowIndex()
        root.gesturePresses = 0
        if (nextMode === "single") singlePanel.decoration = decoration
      }
      const count = root.choiceCount
      // steps is negative when going backwards (a held gesture with direction -1).
      const index = count ? ((root.initialIndex + steps) % count + count) % count : -1
      if (finish) {
        if (root.handlesSwitches && Switcher.togglesGridOnRelease(root.mode, root.gesturePresses)) {
          if (root.gestureStartedInGrid) {
            root.cancelSelection()
            return
          }
          root.source = "shortcut"
          root.currentIndex = index
        } else if (index >= 0) root.selectAt(index)
        else root.close()
      } else {
        root.gesturePresses += 1
        root.open(true)
        // One left half open (the finger let go midway) finishes opening.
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
      let previews = singlePanel.ready ? 1 : 0
      const placed = singlePanel.area ? [singlePanel.area] : []
      for (let index = 0; index < windowCards.count; index++) {
        const card = windowCards.itemAt(index)
        if (!card) continue
        if (card.previewReady) previews++
        placed.push(card.windowBox)
      }
      const groupBoxes = []
      for (let index = 0; index < groupCards.count; index++) {
        const group = groupCards.itemAt(index)
        if (group) groupBoxes.push(group.box)
      }
      return JSON.stringify({ opened: root.opened, reveal: root.reveal, closing: root.closing, source: root.source, workspace: root.workspace?.lastIpcObject?.id ?? root.workspace?.id,
        zoomWorkspaceId: root.zoomWorkspaceId, zoomProgress: root.zoomProgress, fade: root.fade,
        switchProgress: horizontalSwitch.progress, pendingSwitch: horizontalSwitch.pendingToken, origin: root.originWorkspaceId,
        spacesSettling: barMotion.reordering, removingSpaceId: barMotion.removingId, draggedSpaceId: root.draggedSpaceId,
        mode: root.mode, windows: root.windows.length, selected: root.currentIndex,
        previewNamespace: singlePanel.WlrLayershell.namespace, previewTitlebarHeight: singlePanel.barHeight,
        previewOpacity: singlePanel.selectionOpacity, previewFadeDuration: singlePanel.fadeDuration,
        previewReturning: singlePanel.returning, previewReturnDuration: singlePanel.returnDuration,
        previewScale: singlePanel.desktopScale, previewZooming: singlePanel.zooming, previewDesktopReady: singlePanel.desktopCaptured,
        windowWorkspaces: root.windows.map(window => window.workspace?.id),
        selectedAddress: String(root.windows[root.currentIndex]?.address ?? ""), previews,
        background: root.backgroundPath, backdropReady: backdropImage.status === Image.Ready, backgroundReady: backdropImage.status === Image.Ready,
        placed, groupBoxes, selectedGroup: root.selectedGroup,
        spaces: root.spaces, spacesExpanded: root.spacesExpanded, spacesReveal: root.spacesReveal, spaceBoxes: root.spaceBoxes(),
        dragging: String(root.draggedWindow?.address ?? ""), dropTarget: root.dropTargetId })
    }
  }

  // The desktop background inside a miniature monitor, cropped to cover it
  // the same way as on screen. With no resolved background the monitor's
  // plain color remains.
  Component {
    id: desktopBackground
    Image {
      visible: status === Image.Ready
      source: root.gridOpen ? root.backgroundSource : ""
      sourceSize: root.backgroundDecodeSize
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      smooth: true
    }
  }

  WindowPreview {
    id: singlePanel
    confirming: root.closing
    onReturned: if (root.previewOpen && root.closing) root.close()
    screen: root.targetScreen
    candidate: root.previewOpen ? root.windows[root.currentIndex] ?? null : null
    windows: root.windows
    geometryOf: window => root.geometryOf(window)
    onChosen: root.select(candidate)
    onDismissed: root.dismiss()
    onCloseRequested: root.closeWindow(candidate)
  }

  PanelWindow {
    id: panel
    visible: root.gridOpen
    screen: root.targetScreen
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    // Los gestos con un modificador todavía apretado los controla Hyprland.
    WlrLayershell.keyboardFocus: root.gridOpen && root.ownsKeyboard && !root.closing && !root.groupPending && !pendingWorkspace.running
      ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-spaces-overview"

    // When going to another space from the bar, everything fades out together.
    Binding { target: panel.contentItem; property: "opacity"; value: root.fade }
    // Item opacity applies to each child on its own, so fading the view after
    // a zoom would let the dark veil under the zoomed space show through it
    // (a flicker). Drawn as one layer meanwhile, it fades as a single image.
    Binding { target: panel.contentItem; property: "layer.enabled"; value: root.zoomWorkspaceId > 0 }

    Item {
      focus: root.renamingSpaceId === 0
      Keys.onPressed: event => {
        if (!root.ownsKeyboard) return
        if (event.key >= Qt.Key_1 && event.key <= Qt.Key_9 && root.gridGroups[event.key - Qt.Key_1]) {
          root.selectGroup(root.gridGroups[event.key - Qt.Key_1])
        } else if (event.key === Qt.Key_Escape) {
          root.cancelSelection()
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          if (root.currentIndex >= 0 && root.currentIndex < root.choiceCount) root.selectAt(root.currentIndex)
          else if (root.currentWorkspaceId !== root.originWorkspaceId) root.goToSpace(root.currentWorkspaceId)
          else root.dismiss()
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) root.moveSelection(1)
        else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) root.moveSelection(-1)
        else return
        event.accepted = true
      }
    }

    // Mientras las ventanas vuelan, el fondo nítido tapa a las reales en su
    // lugar: la vista desenfocada es translúcida a mitad del gesto y dejaría
    // ver cada ventana dos veces. Se completa en el primer tramo, cuando la
    // miniatura todavía cubre a la real, para fundir su barra y su sombra.
    // La barra de Omarchy queda afuera y se funde con el resto.
    Item {
      id: desktopCover
      readonly property var hyprlandMonitor: root.targetScreen ? Hyprland.monitorFor(root.targetScreen) : null
      readonly property bool fullscreen: root.windows.some(window => window.lastIpcObject?.fullscreen === 2)
      readonly property var insets: fullscreen ? [0, 0, 0, 0] : hyprlandMonitor?.lastIpcObject?.reserved ?? [0, 0, 0, 0]
      // Un video o una imagen dañada no se pueden dibujar acá: queda el color
      // de los escritorios.
      readonly property bool backgroundReady: root.backgroundSource == "" || sharpBackground.status === Image.Ready
        || sharpBackground.status === Image.Error
      // Sin todas las capturas, taparlas dejaría un hueco. Una vez cubiertas
      // no se vuelve atrás: una ventana nueva las mostraría un instante.
      property bool covering: false
      readonly property bool ready: root.gridOpen && backgroundReady && (cardGrid.windowsCaptured || root.reveal >= 1)
      onReadyChanged: if (ready) covering = true
      Connections {
        target: root
        function onGridOpenChanged() { if (!root.gridOpen) desktopCover.covering = false }
      }
      x: insets[0]
      y: insets[1]
      width: parent.width - insets[0] - insets[2]
      height: parent.height - insets[1] - insets[3]
      clip: true
      // Lo que acompaña a las miniaturas aparece recién con las ventanas reales
      // tapadas. Antes se vería sobre ellas y se escondería al llegar la captura.
      readonly property real companionOpacity: covering ? root.reveal : 0
      visible: covering && root.reveal > 0
      opacity: Math.min(1, root.reveal / root.coverReveal)

      Rectangle { anchors.fill: parent; color: "#141a22" }

      Image {
        id: sharpBackground
        x: -desktopCover.x
        y: -desktopCover.y
        width: panel.width
        height: panel.height
        source: root.gridOpen ? root.backgroundSource : ""
        sourceSize: Qt.size(root.targetScreen?.width ?? 0, root.targetScreen?.height ?? 0)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
      }
    }

    // Behind the picker, the blurred desktop background instead of the real
    // windows, with a dark veil so the cards are legible. With no resolved
    // background only the veil remains, more opaque, over the desktop. In grid
    // it appears together with the grid, once the real windows are covered.
    Item {
      anchors.fill: parent
      // Translúcido y sin la capa de arriba, dejaría ver las ventanas reales
      // detrás de sus miniaturas si las capturas tardan.
      opacity: root.gridOpen ? desktopCover.companionOpacity : root.reveal

      Image {
        id: backdropImage
        anchors.fill: parent
        visible: false
        source: root.gridOpen ? root.backgroundSource : ""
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

    // Mission Control spaces bar (grid only).
    Item {
      id: spacesBar
      visible: root.mode === "grid"
      opacity: desktopCover.companionOpacity
      readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
      readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
      readonly property real preferredThumbnailHeight: Math.round(Math.min(150, panel.height * 0.13))
      // Like Mission Control, every space shrinks as spaces are added so that
      // all of them fit on the screen. In whole pixels, so the bar snapshot
      // (barMotion.snapshot) and the real bar are drawn equally sharp.
      readonly property real thumbnailWidth: Spaces.fittedItemWidth(root.spaces.length,
        panel.width - 2 * root.spacesMargin, root.spacesSpacing,
        Math.round(preferredThumbnailHeight * screenWidth / screenHeight))
      readonly property real thumbnailHeight: Math.round(thumbnailWidth * screenHeight / screenWidth)
      readonly property real labelHeight: 30
      readonly property real thumbnailGap: 8
      x: 0
      y: 14
      width: panel.width
      height: labelHeight + (thumbnailHeight + thumbnailGap) * root.spacesReveal

      // Moving the mouse near the top edge enlarges the bar. It takes no clicks:
      // they go to the spaces or, outside them, close the picker.
      MouseArea {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        anchors.topMargin: -spacesBar.y
        height: spacesBar.y + spacesBar.height
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        onContainsMouseChanged: if (containsMouse && root.opened && !root.closing) root.spacesExpanded = true
      }

      // The bar snapshot while Hyprland reorders (see barMotion.snapshot).
      // Not interpolated: at a whole-pixel position it looks the same as the
      // real bar.
      Image {
        x: spacesRow.x
        y: spacesRow.y
        z: 1
        visible: barMotion.frozen
        opacity: barMotion.snapshotOpacity
        source: barMotion.snapshot
        asynchronous: false
        cache: false
        smooth: false
      }

      Row {
        id: spacesRow
        x: Math.round((parent.width - width) / 2)
        spacing: root.spacesSpacing
        opacity: barMotion.frozen && !barMotion.fading ? 0 : 1

        Repeater {
          id: spaceItems
          // By id: a change in the spaces does not rebuild the whole bar.
          model: ScriptModel {
            values: root.gridOpen ? root.spaces : []
            objectProp: "id"
          }

          delegate: Item {
            id: space
            required property var modelData
            required property int index
            // The current data of the space (the model keeps the object the entry
            // was created with).
            readonly property var info: root.spaces.find(item => item.id === modelData.id) ?? modelData
            readonly property bool current: modelData.id === root.currentWorkspaceId
            readonly property bool dropTarget: (!!root.draggedWindow && root.dropTargetId === modelData.id)
              || (root.draggedSpaceId > 0 && root.spaceDropId === modelData.id && !barMotion.reordering)
            readonly property bool draggedSpace: root.draggedSpaceId === modelData.id
            // Being removed: it sinks and then its place closes.
            readonly property bool removing: barMotion.removingId === modelData.id
            // Just added: it slides in from the right edge of the bar.
            property real enterOffset: 0
            property real enterOpacity: 1
            readonly property bool justAdded: root.addedSpaceId === modelData.id && !info.isNew
            onJustAddedChanged: if (justAdded) enter(1)
            Component.onCompleted: if (root.addedSpaceId > 0 && info.isNew) enter(0.5)
            /** Slides in from the right, a share of the way to the bar's edge. */
            function enter(share) {
              enterOffset = Math.max(spacesBar.thumbnailWidth, (spacesBar.width - x) * share)
              enterOpacity = 0
              enterAnimation.restart()
            }
            function finishEntry() {
              if (enterAnimation.running) enterAnimation.complete()
            }
            ParallelAnimation {
              id: enterAnimation
              NumberAnimation {
                target: space
                property: "enterOffset"
                to: 0
                duration: Commons.Style.duration(root.spaceEnterMs)
                easing.type: Easing.OutCubic
              }
              NumberAnimation {
                target: space
                property: "enterOpacity"
                to: 1
                duration: Commons.Style.duration(root.spaceEnterMs)
                easing.type: Easing.OutCubic
              }
            }
            opacity: enterOpacity * (removing ? 1 - barMotion.sink : 1)
            scale: removing ? 1 - 0.45 * barMotion.sink : 1
            // The miniature the space grows from when it is chosen.
            readonly property Item thumbnailItem: thumbnail

            // Ready to be shown: the background loaded and each window captured.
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
            // While dragged, it follows the pointer above the others.
            z: draggedSpace ? 10 : 0
            // While another is dragged, the ones in between make way for it.
            readonly property real reorderOffset: Spaces.reorderShift(index, root.draggedSpaceIndex, root.spaceDropIndex)
              * ((spaceItems.itemAt(root.draggedSpaceIndex)?.width ?? 0) + root.spacesSpacing)
            transform: [
              Translate {
                x: space.draggedSpace ? root.spaceDragOffset : space.reorderOffset
                Behavior on x {
                  enabled: !barMotion.frozen && (!space.draggedSpace || barMotion.reordering)
                  NumberAnimation { duration: Commons.Style.duration(160); easing.type: Easing.OutCubic }
                }
              },
              Translate { x: space.enterOffset }
            ]
            // Never wider than the miniature, so the bar also fits with the names alone.
            readonly property real labelWidth: Math.min(spaceLabel.implicitWidth + 28, spacesBar.thumbnailWidth)
            readonly property var spaceWindows: info.isNew ? []
              : Spaces.windowsForWorkspace(Hyprland.toplevels.values, space.modelData.id)
            readonly property real fullWidth: labelWidth + Math.max(0, spacesBar.thumbnailWidth - labelWidth) * root.spacesReveal
            // A space being removed closes its place, so the others slide over it.
            width: removing ? fullWidth * (1 - barMotion.collapse) : fullWidth
            height: spacesBar.height

            // Click goes to the space (or adds one, on the "+"); dragging it over
            // another moves it to that place.
            // Positions are in panel coordinates, which do not move: the dragged
            // space does move, and measuring against it would make it lag behind
            // the pointer.
            MouseArea {
              id: spacePointer
              property real pressX: 0
              property bool dragging: false
              property bool dragged: false
              anchors.fill: parent
              hoverEnabled: true
              preventStealing: true
              cursorShape: dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
              enabled: !space.removing
              onPressed: mouse => {
                root.beginGridInput()
                pressX = spacePointer.mapToItem(horizontalSwitch.windowLayer, mouse.x, mouse.y).x
                dragging = false
                dragged = false
              }
              onPositionChanged: mouse => {
                if (!pressed || space.info.isNew) return
                const point = spacePointer.mapToItem(horizontalSwitch.windowLayer, mouse.x, mouse.y)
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

            SelectionHalo {
              anchors.fill: thumbnail
              visible: thumbnail.visible
              opacity: thumbnail.opacity
              scale: thumbnail.scale
              transform: Scale { origin.x: thumbnail.width / 2; xScale: thumbnail.growth; yScale: thumbnail.growth }
              radius: thumbnail.radius
              compact: true
              selected: space.dropTarget || space.current
              hovered: spacePointer.containsMouse
            }

            // The space as a miniature: the background and its windows in place.
            ClippingRectangle {
              id: thumbnail
              visible: root.spacesReveal > 0
              opacity: root.spacesReveal
              // Crece escalada, sin cambiar de tamaño: así no se vuelven a
              // crear las texturas de cada escritorio en todos los cuadros.
              readonly property real growth: 0.6 + 0.4 * root.spacesReveal
              x: Math.round((parent.width - width) / 2)
              width: spacesBar.thumbnailWidth
              height: spacesBar.thumbnailHeight
              transform: Scale { origin.x: thumbnail.width / 2; xScale: thumbnail.growth; yScale: thumbnail.growth }
              radius: 8
              color: space.info.isNew ? "#26313e" : "#141a22"
              scale: space.dropTarget ? 1.06 : 1
              Behavior on scale {
                enabled: !barMotion.frozen
                NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic }
              }

              Loader {
                id: thumbnailBackground
                anchors.fill: parent
                active: !space.info.isNew
                sourceComponent: desktopBackground
              }

              Repeater {
                id: miniWindows
                // Per window: moving one does not recapture the others.
                model: ScriptModel { values: root.spacesReveal > 0 ? space.spaceWindows : [] }
                delegate: Item {
                  id: miniWindow
                  required property var modelData
                  readonly property bool captured: miniCapture.hasContent
                  readonly property var area: root.geometryOf(modelData)
                  readonly property real ratio: thumbnail.width / spacesBar.screenWidth
                  // The one being dragged, or the one dropped until Hyprland moves
                  // it, is not shown in the origin space.
                  visible: !!area && modelData !== root.draggedWindow && modelData !== root.droppedWindow
                  x: (area?.x ?? 0) * ratio
                  y: (area?.y ?? 0) * ratio
                  width: (area?.width ?? 0) * ratio
                  height: (area?.height ?? 0) * ratio
                  z: (modelData.lastIpcObject?.floating ? 10000 : 0) - (modelData.lastIpcObject?.focusHistoryID ?? 0)

                  WindowCapture {
                    id: miniCapture
                    anchors.fill: parent
                    windowHandle: miniWindow.modelData.wayland ?? null
                    constraintSize: Qt.size(Math.max(1, miniWindow.width * 2), Math.max(1, miniWindow.height * 2))
                  }
                }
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

            // Remove the space, like the "x" on the Mac. With only one it cannot be
            // removed.
            Rectangle {
              visible: !space.info.isNew && !space.removing && root.spacesReveal > 0 && (spacePointer.containsMouse || removePointer.containsMouse)
              enabled: visible && root.spaces.filter(item => !item.isNew).length > 1
              opacity: enabled ? 1 : 0.4
              x: thumbnail.x + thumbnail.width * (1 - thumbnail.growth) / 2 - width / 3
              y: thumbnail.y - height / 3
              width: 22
              height: 22
              radius: 11
              color: removePointer.containsMouse ? "#d0534f" : "#2b3542"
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
                onClicked: root.startRemovingSpace(space.modelData.id)
              }
            }

            // The name: alone, with the small bar, or below the miniature.
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              y: (spacesBar.thumbnailHeight + spacesBar.thumbnailGap) * root.spacesReveal
              width: nameEditor.visible ? nameEditor.width + 16 : space.labelWidth
              height: spacesBar.labelHeight - 4
              radius: height / 2
              color: nameEditor.visible || space.dropTarget ? "#4a5869" : (space.current ? "#33445a" : (spacePointer.containsMouse ? "#2b3542" : "transparent"))

              Text {
                id: spaceLabel
                visible: !nameEditor.visible
                anchors.centerIn: parent
                text: Spaces.spaceName(space.info, root.spaceNames, strings.t("desktop.defaultName"))
                color: space.current ? "#f3f6fa" : "#c9d3de"
                font.pixelSize: 14
                font.weight: space.current ? Font.DemiBold : Font.Normal
                elide: Text.ElideRight
                width: Math.min(implicitWidth, Math.max(0, space.labelWidth - 20))
                textFormat: Text.PlainText
              }

              // Double click on the name edits it; a click goes to the space,
              // after waiting to make sure it is not a double click.
              MouseArea {
                anchors.fill: parent
                enabled: !space.info.isNew && !space.removing && !nameEditor.visible
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  root.beginGridInput()
                  labelClick.workspaceId = space.modelData.id
                  labelClick.restart()
                }
                onDoubleClicked: root.startRename(space.modelData.id)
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

    // No title, as on the Mac: it only marks the margin and the start of the
    // grid, below the spaces bar.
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

    OverviewSwitch {
      id: horizontalSwitch
      anchors.fill: parent
      duration: Commons.Style.duration(root.switchMs)
      onCommitted: token => root.finishSwitch(token)
    }

    // Grid mode (Super + Tab or three fingers up): every window on the same
    // background, like Mission Control on a Mac (lib/layout.mjs). Each window
    // is placed in its slot and slides to the new one when the grid changes:
    // the window dropped on another space leaves the grid, and the others take
    // its space with a single animation each.
    Item {
      id: cardGrid
      parent: horizontalSwitch.contentLayer
      visible: root.mode === "grid"
      anchors.fill: parent
      readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
      readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
      readonly property int gap: 24
      readonly property int labelHeight: 30
      // Even a single window looks shrunk, like on a Mac.
      readonly property real maximumScale: 0.8
      readonly property real availableWidth: panel.width - 2 * heading.x
      readonly property real gridTop: heading.y + 12
      readonly property real availableHeight: panel.height - gridTop - heading.y
      // Windows outside the grid: the one dropped on another space (until
      // Hyprland moves it). The one being dragged keeps its place, as on the
      // Mac: the others stay still and close the gap only once it is dropped.
      readonly property var excludedWindows: [root.droppedWindow].filter(window => !!window)
      readonly property var positions: root.gridOpen ? Layout.slotPositions(root.windows, excludedWindows) : []
      readonly property bool windowsCaptured: Array.from(children)
        .filter(item => item.previewReady === true).length === root.windows.length
      readonly property int placedCount: positions.filter(position => position >= 0).length
      // Dar al grupo el aspecto del monitor y un tamaño comparable al de
      // una ventana grande. El mismo algoritmo reparte todas las opciones.
      readonly property real desktopScale: 0.78
      readonly property var groupSizes: root.gridGroups.map(() => ({
        x: screenWidth * (1 - desktopScale) / 2, y: screenHeight * (1 - desktopScale) / 2,
        width: screenWidth * desktopScale, height: screenHeight * desktopScale
      }))
      // Every window on the same background, like Mission Control on a Mac:
      // spread from where it is on screen, with one common scale that keeps
      // their relative sizes (lib/layout.mjs). One not reported yet counts as
      // centered.
      readonly property var currentSizes: !root.gridOpen ? [] : root.windows.filter((window, index) => (positions[index] ?? -1) >= 0).map(window => {
        const area = root.geometryOf(window)
        return area ? { x: area.x, y: area.y, width: area.width, height: area.height }
          : { x: screenWidth / 4, y: screenHeight / 4, width: screenWidth / 2, height: screenHeight / 2 }
      }).concat(groupSizes)
      // Hyprland reports each window's geometry one by one (lastIpcObject):
      // after a close, retiling the rest changed currentSizes once per window,
      // and each change recomputed both layouts (lib/layout.mjs), freezing the
      // view for hundreds of milliseconds with many windows. The layout reads
      // one value per batch; a window that enters or leaves the grid still
      // applies at once.
      readonly property DeferredValue deferredSizes: DeferredValue {
        source: cardGrid.currentSizes
        immediate: (previous, next) => (previous?.length ?? -1) !== next.length
      }
      readonly property var placedSizes: deferredSizes.value ?? currentSizes
      // Two layouts, with the bar small and enlarged; while it grows each
      // window goes in a straight line from one to the other, in step with it
      // (slotAt), instead of chasing a layout recomputed every frame.
      function topFor(spacesReveal) {
        return spacesBar.y + spacesBar.labelHeight + (spacesBar.thumbnailHeight + spacesBar.thumbnailGap) * spacesReveal + 20 + 12
      }
      function spaceFor(spacesReveal) {
        const top = topFor(spacesReveal)
        // Same bottom margin as the top one, like the heading.
        return { width: availableWidth, height: Math.max(1, panel.height - top - (top - 12)), gap, labelHeight, maximumScale }
      }
      // With many windows each layout takes tens of milliseconds: once the
      // view is open they are computed in a worker (AsyncLayout.qml), so
      // Hyprland retiling the windows after a close does not freeze it.
      readonly property AsyncLayout layouts: AsyncLayout {
        sizes: cardGrid.placedSizes
        smallSpace: cardGrid.spaceFor(0)
        enlargedSpace: cardGrid.spaceFor(1)
        // Opening and closing, the windows fly to these places: they must be
        // ready in the same frame.
        synchronous: root.reveal < 1 || root.closing
      }
      readonly property var placesSmall: layouts.small
      readonly property var placesEnlarged: layouts.enlarged
      // Only with the grid open: when opening and closing, the windows already
      // fly.
      // While the bar grows the windows follow it frame by frame, without
      // their own animation lagging behind.
      readonly property bool relayoutAnimated: root.reveal >= 1 && !root.closing && (root.spacesReveal <= 0 || root.spacesReveal >= 1)
      readonly property int relayoutMs: 320

      function slotAt(position) {
        const small = placesSmall[position]
        const enlarged = placesEnlarged[position]
        if (!small || !enlarged) return { x: heading.x, y: gridTop, width: 1, height: 1 }
        const place = Layout.blendPlace(
          { x: small.x, y: topFor(0) + small.y, width: small.width, height: small.height },
          { x: enlarged.x, y: topFor(1) + enlarged.y, width: enlarged.width, height: enlarged.height },
          root.spacesReveal)
        return { x: heading.x + place.x, y: place.y, width: place.width, height: place.height }
      }

      Repeater {
        id: groupCards
        model: root.gridOpen ? root.gridGroups.length : 0
        delegate: SnapGroupPreview {
          required property int index
          readonly property var slot: cardGrid.slotAt(cardGrid.placedCount + index)
          group: root.gridGroups[index] ?? null
          title: group ? (index < 9 ? String(index + 1) + "  ·  " : "") + strings.t("snap.group") + "  ·  "
            + root.snapSession.title(group.layout) : ""
          selected: root.selectedGroup === index
          background: desktopBackground
          labelHeight: cardGrid.labelHeight
          duration: cardGrid.relayoutAnimated ? Commons.Style.duration(cardGrid.relayoutMs) : 0
          x: slot.x
          y: slot.y
          width: slot.width
          height: slot.height
          opacity: desktopCover.companionOpacity
          scale: 0.92 + 0.08 * root.reveal
          onPressed: root.beginGridInput()
          onChosen: root.selectGroup(group)
        }
      }

      Repeater {
        id: windowCards
        // Per window: if one goes to another space, the others are not rebuilt.
        model: ScriptModel { values: root.gridOpen ? root.windows : [] }

        delegate: Column {
          id: card
          required property var modelData
          required property int index
          readonly property bool selected: index === root.currentIndex
          readonly property bool previewReady: preview.hasContent
          readonly property bool hovered: pointer.containsMouse || closeButton.hovered
          readonly property var area: root.geometryOf(modelData)
          // Place in the grid, or -1 if the window is outside (dragged or
          // dropped on another space): there it keeps the last one.
          readonly property int slotPosition: cardGrid.positions[index] ?? -1
          readonly property var targetSlot: slotPosition >= 0 ? cardGrid.slotAt(slotPosition) : null
          readonly property bool placed: slotPosition >= 0
          // Size of the window in the grid, without its title.
          property real cardWidth: 1
          property real cardHeight: 1
          // Una tarjeta nueva aparece en su lugar: sin uno anterior, la
          // animación la traería desde la esquina superior izquierda.
          property bool settled: false

          // Reads the slot at that moment and not targetSlot: when a window is
          // taken out, the grid's new size can arrive before its slot -1, and
          // the card would head to the old slot with the new size (diagonally,
          // to another row).
          function applySlot() {
            const position = cardGrid.positions[index] ?? -1
            // Outside the grid it stays still where it was.
            if (position < 0) return
            const slot = cardGrid.slotAt(position)
            x = slot.x
            y = slot.y
            cardWidth = slot.width
            cardHeight = slot.height
            settled = true
          }
          onTargetSlotChanged: applySlot()
          Component.onCompleted: applySlot()
          Behavior on x {
            enabled: card.settled && cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          Behavior on y {
            enabled: card.settled && cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          Behavior on cardWidth {
            enabled: card.settled && cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          Behavior on cardHeight {
            enabled: card.settled && cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          // Place of the window in the panel (status), to check the layout.
          readonly property var windowBox: [Math.round(x + desktop.x + windowFrame.x), Math.round(y + desktop.y + windowFrame.y),
            Math.round(windowFrame.width), Math.round(windowFrame.height)]
          spacing: 6
          // The title appears with the grid; the
          // window goes apart, in horizontalSwitch.windowLayer. Outside the grid (dragged or
          // dropped on another space) it fades out.
          // Its title also fades while the window is dragged.
          property real placedOpacity: placed && root.draggedWindow !== modelData ? 1 : 0
          Behavior on placedOpacity {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          opacity: placedOpacity * desktopCover.companionOpacity
          // When leaving the grid it shrinks and fades out, as if going to the
          // back: the first one shifting right, the last one left, and one in
          // the middle (or the only one) in place.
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

          // Place of the window in the grid, straight on the shared background
          // (no miniature desktop): the destination of flyingWindow, which
          // draws the window and its frame.
          Item {
            id: desktop
            width: card.cardWidth
            height: card.cardHeight

            Item {
              id: windowFrame
              anchors.fill: parent
            }

            // Click chooses the window; dragging it onto a bar space sends it
            // there.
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
                root.beginGridInput()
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
                if (dragging) root.updateDrag(pointer.mapToItem(horizontalSwitch.windowLayer, mouse.x, mouse.y))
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

          // The flying window: with reveal 0 it covers the real window exactly
          // and with reveal 1 it sits in windowFrame. It lives in horizontalSwitch.windowLayer,
          // outside the card, so it does not fade or get clipped with it.
          Rectangle {
            id: flyingWindow
            parent: horizontalSwitch.windowLayer
            visible: root.mode === "grid" && card.modelData !== root.droppedWindow
            readonly property real targetX: cardGrid.x + card.x + desktop.x + windowFrame.x
            readonly property real targetY: cardGrid.y + card.y + desktop.y + windowFrame.y
            readonly property real startX: card.area ? card.area.x : targetX
            readonly property real startY: card.area ? card.area.y : targetY
            readonly property real startWidth: card.area ? card.area.width : windowFrame.width
            readonly property real startHeight: card.area ? card.area.height : windowFrame.height
            // Dragged, it follows the pointer from the point where it was grabbed.
            readonly property bool dragged: root.draggedWindow === card.modelData
            property real dragFactor: dragged ? root.dragScale : 1
            Behavior on dragFactor { NumberAnimation { duration: Commons.Style.duration(220); easing.type: Easing.OutCubic } }
            readonly property real dragWidth: root.dragSize.width * dragFactor
            readonly property real dragHeight: root.dragSize.height * dragFactor
            // Dropped outside a space, it slides back to its card.
            readonly property bool returning: root.returningWindow === card.modelData
            Behavior on x { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on y { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on width { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            Behavior on height { enabled: flyingWindow.returning; NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic } }
            x: dragged ? root.dragPoint.x - root.dragGrab.x * dragWidth : startX + (targetX - startX) * root.reveal
            y: dragged ? root.dragPoint.y - root.dragGrab.y * dragHeight : startY + (targetY - startY) * root.reveal
            width: dragged ? dragWidth : startWidth + (windowFrame.width - startWidth) * root.reveal
            height: dragged ? dragHeight : startHeight + (windowFrame.height - startHeight) * root.reveal
            // La marca de navegación no confirma nada. Esc, clic fuera y
            // gesto de cierre mantienen el apilado que había al entrar.
            readonly property string address: String(card.modelData.address).replace(/^0x/, "")
            readonly property bool confirmed: root.closing && root.departingMembers.includes(address)
            readonly property int position: root.stackingOrder[address] ?? -(card.modelData.lastIpcObject?.focusHistoryID ?? 0)
            z: dragged ? 3000 : confirmed ? 2000 : (card.modelData.lastIpcObject?.floating ? 1000 : 0) + position
            // With no known place there is nowhere to come from: it appears with
            // the grid.
            opacity: !card.area || (root.closing && root.departingMembers.length > 1 && !confirmed) ? root.reveal : 1
            radius: 12 * root.reveal
            // Sin captura todavía se ve la ventana real, sin nada encima: un
            // relleno la oscurecería hasta que llegue la captura, un parpadeo.
            // Con la real ya tapada, el relleno ocupa el lugar que falta.
            readonly property bool drawn: preview.hasContent || desktopCover.covering
            color: preview.hasContent || !drawn ? "transparent" : Qt.rgba(0.149, 0.192, 0.243, root.reveal)

            SelectionHalo {
              anchors.fill: parent
              z: -1
              visible: flyingWindow.drawn
              radius: flyingWindow.radius
              opacity: root.reveal
              selected: card.selected || flyingWindow.dragged
              hovered: card.hovered
            }

            // El recorte se dibuja una vez al tamaño de la ventana real y la
            // placa lo escala. Si cambiara de tamaño con el dedo, cada
            // ventana volvería a crear sus texturas en todos los cuadros.
            CaptureFrame {
              id: captureFrame
              readonly property real shrink: flyingWindow.width / Math.max(1, width)
              width: flyingWindow.startWidth
              height: flyingWindow.startHeight
              transform: Scale {
                xScale: captureFrame.shrink
                yScale: flyingWindow.height / Math.max(1, captureFrame.height)
              }
              captured: preview.hasContent
              radius: flyingWindow.radius / Math.max(0.01, shrink)
              WindowCapture {
                id: preview
                anchors.fill: parent
                windowHandle: card.modelData.wayland ?? null
                // At the real window's resolution, so it looks sharp in its place
                // at the start and the end of the transition.
                constraintSize: Qt.size(flyingWindow.startWidth, flyingWindow.startHeight)
              }
            }

            // Close the window from the grid, like the "x" of a space: it
            // shows on hover, centered on the window's top left corner, once
            // the grid is open and the window is in its place.
            WindowCloseButton {
              id: closeButton
              visible: root.reveal >= 1 && !root.closing && card.placed && !flyingWindow.dragged && !flyingWindow.returning
                && card.hovered
              onActivated: root.closeWindow(card.modelData)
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

    // The chosen space growing from its miniature to the whole screen, drawn at
    // full size (its background and its windows) so it stays sharp; the rest
    // of the view dims behind it.
    Item {
      id: zoomLayer
      anchors.fill: parent
      visible: root.zoomWorkspaceId > 0

      Rectangle {
        anchors.fill: parent
        color: "#192029"
        opacity: root.zoomProgress
      }

      Rectangle {
        id: zoomedSpace
        readonly property real progress: root.zoomProgress
        x: root.zoomFrom.x * (1 - progress)
        y: root.zoomFrom.y * (1 - progress)
        width: root.zoomFrom.width + (zoomLayer.width - root.zoomFrom.width) * progress
        height: root.zoomFrom.height + (zoomLayer.height - root.zoomFrom.height) * progress
        radius: 8 * (1 - progress)
        color: "#141a22"
        clip: true

        Loader {
          anchors.fill: parent
          active: zoomLayer.visible
          sourceComponent: desktopBackground
        }

        Repeater {
          model: ScriptModel {
            values: zoomLayer.visible
              ? Spaces.windowsForWorkspace(Hyprland.toplevels.values, root.zoomWorkspaceId)
              : []
          }
          delegate: Item {
            id: zoomedWindow
            required property var modelData
            readonly property var area: root.geometryOf(modelData)
            readonly property real ratio: zoomedSpace.width / Math.max(1, zoomLayer.width)
            visible: !!area
            x: (area?.x ?? 0) * ratio
            y: (area?.y ?? 0) * ratio
            width: (area?.width ?? 0) * ratio
            height: (area?.height ?? 0) * ratio
            z: (modelData.lastIpcObject?.floating ? 10000 : 0) - (modelData.lastIpcObject?.focusHistoryID ?? 0)

            WindowCapture {
              anchors.fill: parent
              windowHandle: zoomedWindow.modelData.wayland ?? null
              constraintSize: Qt.size(Math.max(1, zoomedWindow.area?.width ?? 1), Math.max(1, zoomedWindow.area?.height ?? 1))
            }
          }
        }
      }
    }
  }
}
