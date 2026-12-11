import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons as Commons
import "lib/spaces.js" as Spaces
import "lib/layout.js" as Layout

// Window picker for the current space. Windows are drawn at the position and
// size they have on screen, so they can be recognized by where they are. Two
// modes: grid (Alt + Tab or three fingers up), one card per window with a
// miniature of the monitor, and single (Alt + `), one window at a time.
// In both modes, like Mission Control, the window leaves its place on screen
// and slides to its card or the miniature (reveal goes from 0 to 1), and on
// selection it returns to its place. In single, switching windows is a
// crossfade.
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

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  property bool opened: false
  readonly property var workspace: Hyprland.focusedMonitor?.activeWorkspace ?? Hyprland.focusedWorkspace
  property var targetScreen: null
  readonly property var windows: Spaces.windowsForWorkspace(Hyprland.toplevels.values, currentWorkspaceId)
  property real latestSerial: 0
  property real activeGesture: 0
  property real cancelledGesture: 0
  property int initialIndex: -1
  property int currentIndex: -1
  property int originWorkspaceId: 0
  // El índice de una ventana solo tiene sentido dentro de su escritorio.
  onCurrentWorkspaceIdChanged: if (opened && ownsKeyboard) currentIndex = -1
  property string mode: "grid"
  // Where the opening came from: "keyboard" (Alt + Tab, Alt + `, with Alt
  // held), "touchpad" or "shortcut" (Ctrl + Super + Up arrow). Unless it is
  // "keyboard", the picker takes the keyboard for Escape, arrows and Enter.
  property string source: "keyboard"
  readonly property bool ownsKeyboard: source !== "keyboard"

  // Spaces bar: false shows only the names and true shows the miniatures.
  property bool spacesExpanded: false
  property real spacesReveal: spacesExpanded ? 1 : 0
  Behavior on spacesReveal { NumberAnimation { duration: Commons.Style.duration(root.spacesDuration); easing.type: Easing.OutCubic } }
  readonly property int spacesDuration: 260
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
  onWindowsChanged: if (droppedWindow && !windows.includes(droppedWindow)) droppedWindow = null
  // Minimum movement, in pixels, for pressing a card to count as a drag.
  readonly property int dragThreshold: 8
  // Over a space the window shrinks, as on the Mac.
  readonly property real dragScale: dropTargetId ? 0.45 : 0.85

  // Bar space being dragged to reorder it, how far it moved from where it was
  // grabbed and the space whose place it will take.
  property int draggedSpaceId: 0
  property real spaceDragOffset: 0
  property int spaceDropId: 0
  readonly property int draggedSpaceIndex: spaces.findIndex(item => item.id === draggedSpaceId)
  readonly property int spaceDropIndex: spaces.findIndex(item => item.id === spaceDropId)
  // Once dropped, the space finishes sliding to its place while Hyprland
  // reorders it; the bar is rebuilt when the new spaces arrive.
  property bool spacesSettling: false
  readonly property int spacesSpacing: 18
  // Space left free at each end of the spaces bar.
  readonly property int spacesMargin: 24
  // When reordering, Hyprland changes several numbers in a row and the bar is
  // rebuilt with miniatures that have to be captured again: meanwhile a
  // snapshot of the already-reordered bar is shown (frozenSpaces), which goes
  // away when the new miniatures are ready.
  property url frozenSpaces: ""
  // Time for the dropped space to finish sliding to its place before the
  // snapshot is taken, and for the new miniatures to be captured.
  readonly property int spacesSlideMs: 170
  // The snapshot goes away when all the miniatures have their captures and
  // their background (checked every spacesReadyPollMs, up to spacesReadyMaxMs),
  // fading out over spacesUnfreezeMs so any difference does not show abruptly.
  readonly property int spacesReadyPollMs: 30
  readonly property int spacesReadyMaxMs: 700
  readonly property int spacesUnfreezeMs: 120
  property real frozenOpacity: 1
  property bool spacesUnfreezing: false
  // The bar animations, turned off while it is rebuilt under the snapshot.
  property bool spacesAnimated: true
  /**
   * The reordered spaces arrived: the drag is cleared right away, under the
   * snapshot and without animation. The dragged space is identified by its
   * number, which Hyprland just changed, so leaving it until the snapshot is
   * removed would move another space and make it return to its place with
   * animation.
   */
  onSpacesChanged: {
    if (removedSpaceTimer.running) clearRemovingSpace()
    if (spacesSettling && frozenSpaces.toString()) settleReorderedSpaces()
  }
  function settleReorderedSpaces() {
    spacesAnimated = false
    draggedSpaceId = 0
    spaceDragOffset = 0
    spaceDropId = 0
    unfreezeTimer.restart()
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
  property real fade: 1

  // Progress of the grid transition: 0 leaves each window at its real place on
  // screen and 1 at its card. With the touchpad it follows the finger.
  property real reveal: 0
  // The grid goes back to 0 before closing.
  property bool closing: false
  // Swiping down with the grid open, which closes it with the finger.
  property bool swipeClosing: false
  // Swipe that is not for the picker (up with the grid already open).
  property bool swipeIgnored: false
  // Duration of a full transition, like Mission Control.
  readonly property int revealDuration: 380
  // In single, the crossfade between one window and the next, and the size
  // the new one grows from.
  readonly property int singleSwitchDuration: 220
  readonly property real singleSwitchScale: 0.94
  // Minimum finger travel for the grid to stay open (or close) on release;
  // below it, it goes back to how it was.
  readonly property real swipeCommitProgress: 0.25
  // Must match swipe_event in workspace-overview.lua.
  readonly property string swipeEventName: "omarchy-spaces-overview"

  // Minimum side, in miniature pixels, of a very small window, so it can be
  // seen and clicked.
  readonly property int minimumWindowSide: 36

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

  /**
   * Opens the picker, or resumes one that was closing. With animate, the grid
   * starts with the windows in their place and unfolds by itself; without it,
   * reveal stays wherever the finger left it.
   */
  function open(animate) {
    if (!opened || closing) originWorkspaceId = currentWorkspaceId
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
    // A partial stretch (the finger let go midway) takes proportionally less.
    revealAnimation.duration = Commons.Style.duration(Math.max(120, revealDuration * Math.abs(target - reveal)))
    revealAnimation.start()
  }

  // Closes by returning each window to its place; a picker that has not
  // unfolded yet closes immediately.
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
    // The chosen one returns to its place above the others.
    root.currentIndex = root.windows.indexOf(window)
    // The keyboard is released first (dismiss goes to closing): while the
    // layer holds it exclusively, Hyprland ignores any focus change.
    root.dismiss()
    pendingFocus.start(address)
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
  // fire the Alt-release shortcut after a click, and without this the next
  // Alt + Tab would follow the already cancelled gesture.
  function dismiss() {
    cancelledGesture = activeGesture
    close()
    Hyprland.dispatch('hl.dsp.submap("reset")')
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
      swipeClosing = direction === "down" && opened && mode === "grid"
      swipeIgnored = direction === "up" ? opened && !closing : !swipeClosing
      // Another upward swipe with the grid open enlarges the spaces bar, as on
      // the Mac.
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
    // Opening and closing are confirmed the same way; if not confirmed, it goes
    // back to how it was.
    const committed = phase === "finish" && progress >= swipeCommitProgress
    const keepOpen = swipeClosing ? !committed : committed
    if (keepOpen) animateReveal(1)
    else close()
  }

  /**
   * Ctrl + Super + Up arrow: opens the grid with the spaces bar already
   * enlarged, or closes it if open, like Ctrl + Up arrow on the Mac.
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

  // Place of each bar space, in panel coordinates.
  function spaceBoxes() {
    const boxes = []
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (!item) continue
      // Place in the row, without the drag offset: this way the target does not
      // change while the spaces make way.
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

  // Removing a space: it sinks into the screen (shrinks and fades, sinkProgress),
  // then its place closes and the others slide over it (collapseProgress), and
  // only then Hyprland removes it. Hyprland renumbers the spaces above it, and
  // the bar knows them by number, so the bar cannot animate after the fact.
  property int removingSpaceId: 0
  property real sinkProgress: 0
  property real collapseProgress: 0
  readonly property int spaceSinkMs: 200
  readonly property int spaceCollapseMs: 200

  function startRemovingSpace(workspaceId) {
    if (removingSpaceId > 0 || !Spaces.removeDesktopCommand(workspaceId)) return
    if (Commons.Style.duration(spaceSinkMs) <= 0) {
      removeSpace(workspaceId)
      return
    }
    removingSpaceId = workspaceId
    sinkProgress = 0
    collapseProgress = 0
    removeAnimation.restart()
  }

  SequentialAnimation {
    id: removeAnimation
    NumberAnimation {
      target: root
      property: "sinkProgress"
      to: 1
      duration: Commons.Style.duration(root.spaceSinkMs)
      easing.type: Easing.OutCubic
    }
    NumberAnimation {
      target: root
      property: "collapseProgress"
      to: 1
      duration: Commons.Style.duration(root.spaceCollapseMs)
      easing.type: Easing.OutCubic
    }
    ScriptAction { script: root.removeSpace(root.removingSpaceId) }
  }

  // Leaves the removal state once Hyprland has the spaces without it, or after
  // a while if it never removes it, so the space comes back.
  Timer {
    id: removedSpaceTimer
    interval: 1500
    onTriggered: root.clearRemovingSpace()
  }

  function clearRemovingSpace() {
    removedSpaceTimer.stop()
    removingSpaceId = 0
    sinkProgress = 0
    collapseProgress = 0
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
   * Drops a dragged space: if it ended up over another, it slides to that
   * place and Hyprland reorders it; otherwise it returns to its own.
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

  // With the space already in place, freezes the bar and requests the reorder.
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

  // The new bar is already built: waits for the miniatures to be captured and
  // then fades out the snapshot.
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

  // If Hyprland does not reorder (or does not report), the bar goes back to how
  // it was.
  Timer {
    id: settleTimer
    interval: 800
    onTriggered: root.finishSpaceDrag()
  }

  function startRename(workspaceId) {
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

  function removeSpace(workspaceId) {
    const command = Spaces.removeDesktopCommand(workspaceId)
    if (!command) return
    if (removingSpaceId > 0) removedSpaceTimer.restart()
    Hyprland.dispatch(command)
    Hyprland.refreshWorkspaces()
    Hyprland.refreshToplevels()
  }

  /**
   * Goes to a bar space: the picker releases the keyboard, fades out and
   * Hyprland shows the space (retries like pendingFocus, because while the
   * layer holds the keyboard Hyprland may ignore the change).
   */
  function goToSpace(workspaceId) {
    if (!(workspaceId > 0) || zoomAnimation.running) return
    cancelledGesture = activeGesture
    closing = true
    revealAnimation.stop()
    Hyprland.dispatch('hl.dsp.submap("reset")')
    // Like Mission Control, the chosen space grows from its miniature until it
    // fills the screen; Hyprland switches once it does, under the same image.
    const from = spaceThumbnailRect(workspaceId)
    if (from && Commons.Style.duration(spaceZoomMs) > 0) {
      // The order and place of the windows in the zoom come from Hyprland's
      // latest data, not what it reported when the view opened.
      Hyprland.refreshToplevels()
      zoomFrom = from
      zoomWorkspaceId = workspaceId
      zoomAnimation.restart()
      return
    }
    fadeAnimation.start()
    pendingWorkspace.start(workspaceId)
  }

  // Zoom from a bar miniature to the whole screen when choosing a space.
  // Slow and soft like Mission Control's.
  readonly property int spaceZoomMs: 420
  // After switching, Hyprland fades the space's windows in (its fadeIn
  // animation). The view waits for that before fading out: otherwise the
  // half-shown space flickers through it.
  readonly property int spaceZoomSettleMs: 220
  // A gentle start and a long, soft landing (CSS "ease"), closer to Mission
  // Control than the shell's quick ease-out.
  readonly property var spaceZoomCurve: [0.25, 0.1, 0.25, 1.0, 1.0, 1.0]
  // Space growing, its miniature's place in the panel, and how far it has grown
  // (0 at the miniature, 1 filling the screen).
  property int zoomWorkspaceId: 0
  property rect zoomFrom: Qt.rect(0, 0, 0, 0)
  property real zoomProgress: 0

  /** After a zoom, fades the view once Hyprland is showing the chosen space. */
  function revealSwitchedSpace() {
    if (zoomWorkspaceId > 0 && !fadeAnimation.running) zoomSettleTimer.restart()
  }

  Timer {
    id: zoomSettleTimer
    interval: root.spaceZoomSettleMs
    onTriggered: if (root.zoomWorkspaceId > 0 && !fadeAnimation.running) fadeAnimation.start()
  }

  /** Place of a space's miniature in the panel, or null if it is not shown. */
  function spaceThumbnailRect(workspaceId) {
    for (let index = 0; index < spaceItems.count; index++) {
      const item = spaceItems.itemAt(index)
      if (!item || item.modelData.id !== workspaceId || !item.thumbnailItem?.visible) continue
      const thumbnail = item.thumbnailItem
      if (thumbnail.width <= 0 || thumbnail.height <= 0) return null
      const corner = thumbnail.mapToItem(zoomLayer, 0, 0)
      return Qt.rect(corner.x, corner.y, thumbnail.width, thumbnail.height)
    }
    return null
  }

  NumberAnimation {
    id: zoomAnimation
    target: root
    property: "zoomProgress"
    from: 0
    to: 1
    duration: Commons.Style.duration(root.spaceZoomMs)
    easing.type: Easing.Bezier
    easing.bezierCurve: root.spaceZoomCurve
    // The view fades once Hyprland shows the space (pendingWorkspace), so the
    // full-size image is never replaced by the space being left.
    onFinished: pendingWorkspace.start(root.zoomWorkspaceId)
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
      root.zoomWorkspaceId = 0
      root.zoomProgress = 0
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
        root.revealSwitchedSpace()
        return
      }
      if (attempts >= maximumAttempts) {
        console.warn("workspace-overview: Hyprland did not show space " + workspaceId + " after " + attempts + " attempts")
        stop()
        root.revealSwitchedSpace()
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
  readonly property bool handlesSwitches: opened && !closing
  onHandlesSwitchesChanged: Hyprland.dispatch("function() " + overviewVisibleGlobal + " = " + handlesSwitches + " end")
  readonly property int switchMs: 320
  // Fraction of the width the windows shift when switching.
  readonly property real switchShift: 0.25
  // 1: the new one is on the right (the windows go off to the left).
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

  /** Snapshot of the current windows, then the real switch and the slide. */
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
      if (parts[0] === root.desktopIdEventName && parts.length === 3) {
        if (root.opened && root.originWorkspaceId === Number(parts[1]))
          root.originWorkspaceId = Number(parts[2])
        return
      }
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

  // Opened from the touchpad there is no Alt to release: the keyboard picks.
  function moveSelection(offset) {
    const count = windows.length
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

  // Alt + Tab, Alt + Shift + Tab and Alt + ` (hypr/overview.lua): one call per
  // Tab press and one more, with finish, when Alt is released.
  function handleGesture(serial, identifier, steps, finish, mode) {
      if (serial <= root.latestSerial || identifier === root.cancelledGesture) return
      root.latestSerial = serial
      if (identifier !== root.activeGesture) {
        root.activeGesture = identifier
        // An already open picker (for example, from the touchpad) is reused:
        // Tab advances from the window it has marked, without closing it and
        // reopening it. The keyboard takes over, so it releases the keyboard
        // it had taken for Escape, arrows and Enter.
        const reuse = root.opened && !root.closing && root.currentIndex >= 0
        root.source = "keyboard"
        if (!root.opened) root.mode = mode === "single" ? "single" : "grid"
        root.initialIndex = reuse ? root.currentIndex : root.activeWindowIndex()
      }
      const count = root.windows.length
      // steps is negative when going backwards (Alt + Shift + Tab).
      const index = count ? ((root.initialIndex + steps) % count + count) % count : -1
      if (finish) {
        if (index >= 0) root.select(root.windows[index])
        else root.close()
      } else {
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
        windowWorkspaces: root.windows.map(window => window.workspace?.id),
        selectedAddress: String(root.windows[root.currentIndex]?.address ?? ""), previews,
        background: root.backgroundPath, backdropReady: backdropImage.status === Image.Ready, backgroundReady: (root.mode === "single" ? singleBackground : windowCards.itemAt(0)?.backgroundImage)?.item?.status === Image.Ready,
        columns: cardGrid.columns, card: [Math.round(cardGrid.cardWidth), Math.round(cardGrid.cardHeight)], placed,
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
    // Opened from the touchpad it takes the keyboard for Escape, arrows and
    // Enter; with Alt + Tab Hyprland handles it, so it does not take it.
    WlrLayershell.keyboardFocus: root.opened && root.ownsKeyboard && !root.closing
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
        if (event.key === Qt.Key_Escape) {
          // Evitar recrear un escritorio eliminado durante la navegación.
          const origin = root.originWorkspaceId
          if (origin === root.currentWorkspaceId) root.dismiss()
          else if (root.spaces.some(space => !space.isNew && space.id === origin)) root.goToSpace(origin)
          else root.goToSpace(root.currentWorkspaceId)
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
          const selected = root.windows[root.currentIndex]
          if (selected) root.select(selected)
          else if (root.currentWorkspaceId !== root.originWorkspaceId) root.goToSpace(root.currentWorkspaceId)
          else root.dismiss()
        } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Tab) root.moveSelection(1)
        else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up || event.key === Qt.Key_Backtab) root.moveSelection(-1)
        else return
        event.accepted = true
      }
    }

    // Behind the picker, the blurred desktop background instead of the real
    // windows, with a dark veil so the cards are legible. With no resolved
    // background only the veil remains, more opaque, over the desktop. In grid
    // it appears together with the grid, so at first the real windows show.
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

    // Mission Control spaces bar (grid only).
    Item {
      id: spacesBar
      visible: root.mode === "grid"
      opacity: root.reveal
      readonly property real screenWidth: Math.max(1, root.targetScreen?.width ?? 1)
      readonly property real screenHeight: Math.max(1, root.targetScreen?.height ?? 1)
      readonly property real preferredThumbnailHeight: Math.round(Math.min(150, panel.height * 0.13))
      // Like Mission Control, every space shrinks as spaces are added so that
      // all of them fit on the screen. In whole pixels, so the bar snapshot
      // (frozenSpaces) and the real bar are drawn equally sharp.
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

      // The bar snapshot while Hyprland reorders (see frozenSpaces).
      // Not interpolated: at a whole-pixel position it looks the same as the
      // real bar.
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
          // By id: a change in the spaces does not rebuild the whole bar.
          model: ScriptModel {
            values: root.opened ? root.spaces : []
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
              || (root.draggedSpaceId > 0 && root.spaceDropId === modelData.id && !root.spacesSettling)
            readonly property bool draggedSpace: root.draggedSpaceId === modelData.id
            // Being removed: it sinks and then its place closes.
            readonly property bool removing: root.removingSpaceId === modelData.id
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
            opacity: enterOpacity * (removing ? 1 - root.sinkProgress : 1)
            scale: removing ? 1 - 0.45 * root.sinkProgress : 1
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
                  enabled: root.spacesAnimated && (!space.draggedSpace || root.spacesSettling)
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
            width: removing ? fullWidth * (1 - root.collapseProgress) : fullWidth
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

            // The space as a miniature: the background and its windows in place.
            Rectangle {
              id: thumbnail
              visible: root.spacesReveal > 0
              opacity: root.spacesReveal
              x: Math.round((parent.width - width) / 2)
              width: Math.round(spacesBar.thumbnailWidth * (0.6 + 0.4 * root.spacesReveal))
              height: Math.round(spacesBar.thumbnailHeight * (0.6 + 0.4 * root.spacesReveal))
              radius: 8
              color: space.info.isNew ? "#26313e" : "#141a22"
              // The border goes in frameBorder, above the windows: a maximized
              // one does not cover it.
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

                  ScreencopyView {
                    id: miniCapture
                    anchors.fill: parent
                    captureSource: miniWindow.modelData.wayland ?? null
                    live: false
                    constraintSize: Qt.size(Math.max(1, miniWindow.width * 2), Math.max(1, miniWindow.height * 2))
                    // If the bar was rebuilt before capturing, this miniature no
                    // longer exists (root is undefined) and there is nothing to do.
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

            // Remove the space, like the "x" on the Mac. With only one it cannot be
            // removed.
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
                onClicked: root.startRemovingSpace(space.modelData.id)
              }
            }

            // The name: alone, with the small bar, or below the miniature.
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
                width: Math.min(implicitWidth, Math.max(0, space.labelWidth - 20))
                textFormat: Text.PlainText
              }

              // Double click on the name edits it; a click goes to the space,
              // after waiting to make sure it is not a double click.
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

    // Single mode (Alt + `): one window at a time, in its place. The miniature
    // and the title appear with reveal; the window goes apart, in flyingLayer.
    Column {
      id: singleColumn
      visible: root.mode === "single"
      opacity: root.reveal
      anchors.centerIn: parent
      spacing: 18

      // The monitor as a miniature, with the same proportions.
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

          // Place of the window in the miniature: the destination of
          // singleWindow, and where to click to choose it.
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

            // The flying window: with reveal 0 it covers the real window exactly
            // and with reveal 1 it sits in the miniature. Only the marked one is
            // seen; when switching windows, the previous one fades out and the
            // new one appears with a slight zoom.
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
              // With no capture yet, the real window underneath shows through.
              color: preview.hasContent ? "transparent" : Qt.rgba(0.149, 0.192, 0.243, root.reveal)

              ScreencopyView {
                id: preview
                anchors { fill: parent; margins: singleWindow.frameWidth * root.reveal }
                captureSource: card.modelData.wayland ?? null
                live: false
                // At the real window's resolution, sharp at the start and the end.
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

      // Title of the marked window.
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

    // Grid mode (Alt + Tab): one card per window, at the largest size that
    // fits (lib/layout.js). Each card is placed in its slot and slides to the
    // new one when the grid changes: the window dragged to another space
    // leaves the grid as soon as the drag starts, and the others take its
    // space with a single animation each.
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
      // Windows outside the grid: the one being dragged and the one dropped on
      // another space (until Hyprland moves it).
      readonly property var excludedWindows: [root.draggedWindow, root.droppedWindow].filter(window => !!window)
      readonly property var positions: Layout.slotPositions(root.windows, excludedWindows)
      readonly property int placedCount: positions.filter(position => position >= 0).length
      readonly property var size: Layout.gridSize(placedCount, { availableWidth, availableHeight, gap, labelHeight,
        maximumCardWidth, screenWidth, screenHeight })
      readonly property int columns: size.columns
      readonly property real cardWidth: size.width
      readonly property real cardHeight: size.height
      // Only with the grid open: when opening and closing, the windows already
      // fly.
      readonly property bool relayoutAnimated: root.reveal >= 1 && !root.closing
      readonly property int relayoutMs: 320

      function slotAt(position) {
        return Layout.cardSlot(position, placedCount, size, { panelWidth: panel.width, top: gridTop, availableHeight, gap, labelHeight })
      }

      Repeater {
        id: windowCards
        // Per window: if one goes to another space, the others are not rebuilt.
        model: ScriptModel { values: root.opened ? root.windows : [] }

        delegate: Column {
          id: card
          required property var modelData
          required property int index
          readonly property bool selected: index === root.currentIndex
          readonly property bool previewReady: preview.hasContent
          readonly property alias backgroundImage: cardBackground
          readonly property var area: root.geometryOf(modelData)
          // Place in the grid, or -1 if the window is outside (dragged or
          // dropped on another space): there it keeps the last one.
          readonly property int slotPosition: cardGrid.positions[index] ?? -1
          readonly property var targetSlot: slotPosition >= 0 ? cardGrid.slotAt(slotPosition) : null
          readonly property bool placed: slotPosition >= 0
          property real cardWidth: 1
          readonly property real cardHeight: cardWidth * cardGrid.screenHeight / cardGrid.screenWidth
          readonly property real ratio: cardWidth / cardGrid.screenWidth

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
          // The miniature monitor and the title appear with the grid; the
          // window goes apart, in flyingLayer. Outside the grid (dragged or
          // dropped on another space) it fades out.
          property real placedOpacity: placed ? 1 : 0
          Behavior on placedOpacity {
            enabled: cardGrid.relayoutAnimated
            NumberAnimation { duration: Commons.Style.duration(cardGrid.relayoutMs); easing.type: Easing.OutCubic }
          }
          opacity: placedOpacity * root.reveal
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

          // The miniature monitor, with the window in its place.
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

            // Place of the window within its card: the destination of flyingWindow.
            Item {
              id: windowFrame
              width: Math.min(desktop.width, Math.max(root.minimumWindowSide, (card.area?.width ?? cardGrid.screenWidth / 2) * card.ratio))
              height: Math.min(desktop.height, Math.max(root.minimumWindowSide, (card.area?.height ?? cardGrid.screenHeight / 2) * card.ratio))
              x: Math.max(0, Math.min(desktop.width - width, card.area ? card.area.x * card.ratio : (desktop.width - width) / 2))
              y: Math.max(0, Math.min(desktop.height - height, card.area ? card.area.y * card.ratio : (desktop.height - height) / 2))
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

          // The flying window: with reveal 0 it covers the real window exactly
          // and with reveal 1 it sits in windowFrame. It lives in flyingLayer,
          // outside the card, so it does not fade or get clipped with it.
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
            // Dragged, it follows the pointer from the point where it was grabbed.
            readonly property bool dragged: root.draggedWindow === card.modelData
            property real dragFactor: dragged ? root.dragScale : 1
            Behavior on dragFactor { NumberAnimation { duration: Commons.Style.duration(140); easing.type: Easing.OutCubic } }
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
            // Stacked as on screen (the most recently focused on top), and the
            // chosen one above while it returns to its place.
            z: dragged ? 2000 : (card.selected && root.closing ? 1000 : 500 - (card.modelData.lastIpcObject?.focusHistoryID ?? 0))
            // With no known place there is nowhere to come from: it appears with
            // the grid.
            opacity: card.area ? 1 : root.reveal
            radius: 4 * root.reveal
            // With no capture yet, the real window underneath shows through.
            color: preview.hasContent ? "transparent" : Qt.rgba(0.149, 0.192, 0.243, root.reveal)

            ScreencopyView {
              id: preview
              anchors { fill: parent; margins: flyingWindow.frameWidth * root.reveal }
              captureSource: card.modelData.wayland ?? null
              live: false
              // At the real window's resolution, so it looks sharp in its place
              // at the start and the end of the transition.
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

    // Above the cards, the grid's flying windows. It takes no mouse: clicks
    // reach the cards below.
    Item {
      id: flyingLayer
      anchors.fill: parent
      opacity: root.switchProgress
      transform: Translate { x: root.incomingX }
    }

    // The windows of the outgoing space, when switching with the view open.
    Item {
      id: outgoingLayer
      anchors.fill: parent
      visible: root.switchProgress < 1 && root.outgoingCards != ""
      opacity: 1 - root.switchProgress
      transform: Translate { x: root.outgoingX }
      Image { anchors.fill: parent; source: root.outgoingCards; cache: false; smooth: false }
      Image { anchors.fill: parent; source: root.outgoingWindows; cache: false; smooth: false }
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

            ScreencopyView {
              id: zoomCapture
              anchors.fill: parent
              captureSource: zoomedWindow.modelData.wayland ?? null
              live: false
              constraintSize: Qt.size(Math.max(1, zoomedWindow.area?.width ?? 1), Math.max(1, zoomedWindow.area?.height ?? 1))
              Component.onCompleted: Qt.callLater(function() {
                if (typeof root !== "undefined" && root.opened && zoomCapture.captureSource) zoomCapture.captureFrame()
              })
            }
          }
        }
      }
    }
  }
}
