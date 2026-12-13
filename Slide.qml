import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Io
import qs.Commons as Commons
import "lib/spaces.js" as Spaces
import "lib/strip.js" as Strip

// Draws the desktop switch as on a Mac (see workspace-swipe.lua): the whole
// current desktop, wallpaper included, slides out and the neighboring one comes
// in with a dark strip between the two. It sits below the bar, which stays still.
//
// The current desktop is a screenshot of the screen, taken before showing
// anything (the layer starts transparent), so the first frame is identical to
// what is on screen. The neighboring desktop is built from the wallpaper and a
// capture of each of its windows in place. Hyprland only switches desktops at
// the end, underneath this layer, and the layer goes away once it has.
Item {
  id: root

  // Must match swipe_event and workspace_swipe_done_function in the Lua.
  readonly property string eventName: "omarchy-spaces-slide"
  readonly property string doneFunction: "omarchy_spaces_slide_done"
  // Asks Lua to switch desktops right away, under the strip, once the screen is
  // captured: the bar then shows each destination while the strip slides.
  readonly property string commitFunction: "omarchy_spaces_slide_commit"
  // Destination already requested, so each one is asked for once.
  property int earlyCommittedId: 0

  property bool active: false
  property int token: 0
  // Captured desktop, at slot 0 of the strip.
  property int currentId: 0
  // Desktops of the strip outside slot 0 (position, workspaceId). It is a
  // ListModel so that chaining swipes does not recreate or recapture the
  // desktops that were already there.
  ListModel { id: stripDesktops }
  // Slot of the strip where the current gesture started: 0, or the destination
  // of the previous swipe if the new one started while the strip was still
  // moving.
  property int originIndex: 0
  // Slot of the strip where the slide ends.
  property int targetIndex: 0
  // Visible position of the strip: 0 is the captured desktop, 1 the one on the
  // right fully shown and -1 the one on the left. The spring moves it toward
  // goal.
  property real offset: 0
  property real velocity: 0
  property real goal: 0
  property bool springMoving: false
  // Confirmed destination, waiting for Hyprland to switch desktops.
  property int committedId: 0
  // The gesture has started and the finger is still down.
  property bool following: false
  property var targetScreen: null
  property var targetMonitor: null
  property color activeBorderColor: "transparent"
  property color inactiveBorderColor: "transparent"
  property int borderSize: 0
  // Titlebar of the windows of floating desktops (hypr/titlebars.lua): drawn
  // in the copy too, so it does not vanish while the desktop slides in.
  property color titlebarColor: "transparent"
  property int titlebarHeight: 0
  readonly property string floatingDesktopTag: "omarchy-floating-workspace"
  // Same buttons as hypr/titlebars.lua: padding, size, gap and colors.
  readonly property int titlebarPadding: 10
  readonly property int titlebarButtonSize: 14
  readonly property int titlebarButtonGap: 8
  readonly property var titlebarButtonColors: ["#ff5f57", "#febc2e", "#28c840"]

  // Dark strip between desktops, as on a Mac.
  readonly property int desktopGap: 48
  readonly property color gapColor: "#0b0d10"
  // Critically damped spring (no bounce), in radians per second.
  // While the finger is down it follows it closely but smooths out jumps: a
  // quick flick that crosses several desktops in 50 ms is seen sliding.
  // On release it is softer, keeps the velocity it had and lands in ~0.6 s, as
  // on a Mac, no matter how fast the gesture was.
  readonly property real followStiffness: 26
  readonly property real settleStiffness: 11
  readonly property real restDistance: 0.002
  readonly property real restVelocity: 0.02
  // Integration step, so that one long frame does not destabilize the spring.
  readonly property real springStep: 0.004
  // With no desktop on that side, the strip resists and goes no further than this.
  readonly property real edgeResistance: 0.06
  // If Hyprland does not report the desktop change, the layer goes away anyway.
  readonly property int hideTimeoutMs: 600

  // Bar area (reserved at the top of the monitor), which does not slide.
  readonly property int topInset: targetMonitor?.lastIpcObject?.reserved?.[1] ?? 0
  readonly property bool captureReady: currentCapture.hasContent
  onCaptureReadyChanged: requestEarlySwitch()

  /**
   * Switches Hyprland to the confirmed destination before the strip arrives.
   * Only once the screen is captured (the strip covers the real desktop) and
   * the finger is up, since until then there is no destination.
   */
  function requestEarlySwitch() {
    if (!active || !captureReady || following || !committedId || committedId === earlyCommittedId) return
    earlyCommittedId = committedId
    Hyprland.dispatch("function() " + commitFunction + "(" + token + ", " + committedId + ") end")
  }

  // Current Omarchy desktop wallpaper, the same one the window picker uses.
  // Animated wallpapers (video) fall back to a flat color.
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

  // Desktop shown at slot position of the strip (0 if none).
  function workspaceAt(position) {
    if (position === 0) return currentId
    const row = stripRow(position)
    return row < 0 ? 0 : stripDesktops.get(row).workspaceId
  }

  // Puts desktop workspaceId at slot position (0 removes it). Slot 0 is the
  // capture and cannot be changed: returns false if it does not match.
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
    titlebarColor = fields[3] || "transparent"
    titlebarHeight = Number(fields[4]) || 0
  }

  // Sets up the layer over the active monitor and captures the screen as it is.
  // fields: token current previous next borders...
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
  }

  /**
   * A new swipe while the strip is still moving toward where the gesture
   * starts: it continues on the same strip, from where it is and with its
   * velocity, instead of cutting off and recapturing the screen. Returns false
   * if the strip is not usable (a different starting desktop) and a fresh start
   * is needed.
   */
  function continueStrip(fields) {
    const startId = Number(fields[1])
    if (!active || !captureReady || following || workspaceAt(targetIndex) !== startId) return false
    const base = targetIndex
    // Slot 0 is the capture: if it lands as a neighbor, it must match.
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

  // La grilla toma el control sin esperar al resorte ni a la captura.
  // Lua aplica una sola vez el destino que el usuario ya confirmó.
  // Event of the window switcher (Overview.qml, window-cycle.lua).
  readonly property string switcherEventName: "omarchy-spaces-switcher"

  function interrupt() {
    if (!active) return
    if (committedId) Hyprland.dispatch("function() " + doneFunction + "(" + token + ") end")
    hideNow()
  }

  function hideNow() {
    springMoving = false
    hideTimer.stop()
    active = false
    following = false
    committedId = 0
    earlyCommittedId = 0
  }

  // With no desktop on that side, the strip barely moves.
  function resisted(value) {
    if (value > 0 && !workspaceAt(originIndex + 1)) return Math.min(value * 0.2, edgeResistance)
    if (value < 0 && !workspaceAt(originIndex - 1)) return Math.max(value * 0.2, -edgeResistance)
    return Math.max(-1, Math.min(1, value))
  }

  function moveTo(target) {
    goal = target
    springMoving = true
  }

  // Advances the spring dt seconds; once at rest with no finger down, it finishes.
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
    // It does not move until the capture is ready: this way it starts from the real screen.
    running: root.active && root.springMoving && root.captureReady
    onTriggered: root.stepSpring(frameTime)
  }

  /**
   * A repeated shortcut while the strip is sliding: the strip keeps going to
   * the new destination, without cutting off or recapturing the screen, with
   * the desktops in order (see Strip.extendTarget). It never discards the
   * destination: Lua switches to that desktop when the strip ends, and if the
   * strip landed on another one, the switch would be a jump with no animation.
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
    requestEarlySwitch()
  }

  // Ends the slide: with a destination, asks Lua to switch desktops and waits
  // for Hyprland to do it; with no destination, the layer goes away.
  function settle() {
    if (!committedId) {
      hideNow()
      return
    }
    // Lua is always notified, even if there is nothing to switch (we went back
    // to the starting desktop): otherwise the next shortcut would follow this
    // already closed strip instead of starting a new one.
    Hyprland.dispatch("function() " + doneFunction + "(" + token + ") end")
    if (shownWorkspaceId === committedId) {
      hideNow()
      return
    }
    hideTimer.restart()
  }

  // The layer goes away as soon as Hyprland shows the destination desktop, if
  // the strip has already arrived (a chained swipe switches desktops while the
  // strip is moving, and then the layer stays).
  readonly property int shownWorkspaceId: targetMonitor?.activeWorkspace?.id ?? 0
  onShownWorkspaceIdChanged: if (active && committedId && shownWorkspaceId === committedId
    && !(springMoving && captureReady)) hideNow()

  Timer {
    id: hideTimer
    interval: root.hideTimeoutMs
    onTriggered: root.hideNow()
  }

  // Sin una captura no hay cuadros del resorte. Liberar la capa y confirmar
  // el destino aun si el monitor se desconecta durante el desplazamiento.
  Timer {
    interval: root.hideTimeoutMs
    running: root.active && !root.following && !root.captureReady
    onTriggered: root.interrupt()
  }

  function handleEvent(phase, fields) {
    if (phase === "start") {
      if (!continueStrip(fields)) begin(fields)
      earlyCommittedId = 0
      following = true
      return
    }
    if (phase === "animate") {
      // animate token from to borders...: the destination goes on the side that
      // corresponds to its number.
      const from = Number(fields[1])
      const to = Number(fields[2])
      if (active && captureReady && !following && workspaceAt(targetIndex) === from) {
        token = Number(fields[0])
        earlyCommittedId = 0
        committedId = from
        extend(token, to)
        return
      }
      const forward = to > from
      // Every border and titlebar field goes on, however many there are.
      begin([fields[0], from, forward ? 0 : to, forward ? to : 0, ...fields.slice(3)])
      following = false
      committedId = to
      targetIndex = forward ? 1 : -1
      moveTo(targetIndex)
      requestEarlySwitch()
      return
    }
    if (phase === "extend") {
      extend(Number(fields[0]), Number(fields[1]))
      return
    }
    if (Number(fields[0]) !== token || !active) return
    if (phase === "cancel") {
      hideNow()
    } else if (phase === "update") {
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
      requestEarlySwitch()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom") return
      const parts = String(event.data).split(" ")
      // Alt + Tab chose a window (window-cycle.lua): the slide stops drawing
      // over it and Lua still applies the desktop already confirmed.
      if (parts[0] === root.switcherEventName && parts[1] === "focus-elsewhere") {
        root.interrupt()
        return
      }
      if (parts[0] !== root.eventName || parts.length < 3) return
      root.handleEvent(parts[1], parts.slice(2))
    }
  }

  // A desktop that is not visible: the wallpaper and each window in place, with its border.
  Component {
    id: composedDesktop
    Item {
      id: desktop
      property int workspaceId: 0
      readonly property var windows: Spaces.windowsForWorkspace(Hyprland.toplevels.values, desktop.workspaceId)
      // The window that will end up focused gets the active border.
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
          readonly property var tags: details?.tags ?? []
          // The titlebar goes above the window, inside its border. Chromium
          // browsers also get one: Omarchy gives them a titlebar when they use
          // the system title bar, and Hyprland does not tell which ones draw
          // their own frame.
          readonly property int bar: root.titlebarHeight > 0 && tags.includes(root.floatingDesktopTag) ? root.titlebarHeight : 0
          visible: known
          x: known ? details.at[0] - (root.targetScreen?.x ?? 0) - root.borderSize : 0
          y: known ? details.at[1] - (root.targetScreen?.y ?? 0) - root.topInset - root.borderSize - bar : 0
          width: known ? details.size[0] + 2 * root.borderSize : 0
          height: known ? details.size[1] + 2 * root.borderSize + bar : 0
          // Floating windows on top of the others and, among equals, the most recently focused.
          z: (details?.floating ? 10000 : 0) - (details?.focusHistoryID ?? 0)
          color: modelData === desktop.focusedWindow ? root.activeBorderColor : root.inactiveBorderColor

          Rectangle {
            visible: windowCard.bar > 0
            x: root.borderSize
            y: root.borderSize
            width: parent.width - 2 * root.borderSize
            height: windowCard.bar
            color: root.titlebarColor
            Row {
              x: root.titlebarPadding
              anchors.verticalCenter: parent.verticalCenter
              spacing: root.titlebarButtonGap
              Repeater {
                model: root.titlebarButtonColors
                delegate: Rectangle {
                  required property var modelData
                  width: root.titlebarButtonSize
                  height: width
                  radius: width / 2
                  color: modelData
                }
              }
            }
          }

          WindowCapture {
            anchors { fill: parent; margins: root.borderSize; topMargin: root.borderSize + windowCard.bar }
            windowHandle: windowCard.modelData.wayland ?? null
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

    // Below the bar. Nothing is drawn until the capture is ready, so the real
    // screen stays visible.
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

        // Current desktop: the captured screen, without the bar.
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
