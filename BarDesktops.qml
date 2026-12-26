import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import "lib/spaces.js" as Spaces
import qs.Commons
import qs.Ui
import qs.Commons as Commons

// Desktops widget for the bar, in place of Omarchy's omarchy.workspaces. It is
// Omarchy's widget (MIT, https://github.com/omacom/omarchy) with the desktop
// range of this plugin: a single monitor can have up to 16 desktops, numbered
// 1-16 in one row, instead of showing 11-16 apart as visitors numbered again
// from 1 (see hypr/range.lua and lib/spaces.js).
BarWidget {
  id: root
  moduleName: "gmodarelli.spaces"
  required property Item popoutOwner

  // Every monitor has workspaces 1-10 of its own, which Hyprland numbers in a
  // block of ten per monitor: 1-10, 11-20, and so on (see
  // default/hypr/monitor-workspaces.lua). Each bar shows its own monitor's block,
  // numbered 1-10, and the one that monitor shows, whichever monitor has focus.
  readonly property int slots: Spaces.slotsPerMonitor

  readonly property var monitor: {
    var window = root.QsWindow.window
    var screen = window ? window.screen : null
    return screen ? Hyprland.monitorFor(screen) : Hyprland.focusedMonitor
  }
  readonly property string monitorName: root.monitor ? root.monitor.name : ""

  // Connector -> block, from the file Hyprland keeps them in.
  property var blocks: ({})

  function readBlocks(text) {
    var next = {}
    var lines = String(text || "").split("\n")
    for (var i = 0; i < lines.length; i++) {
      var fields = lines[i].split("\t")
      if (fields.length >= 3 && fields[1] !== "") next[fields[1]] = parseInt(fields[0], 10)
    }
    root.blocks = next
  }

  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/monitors/workspaces"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: root.readBlocks(text())
    onLoadFailed: root.readBlocks("")
  }

  function blockOf(id) {
    return Math.floor((id - 1) / root.slots)
  }

  // Desktops this monitor can have: up to 16 when it is the only one.
  readonly property int capacity: Spaces.desktopCapacity(Hyprland.monitors.values.length)
  readonly property int firstId: root.block * root.slots + 1

  function inRange(id) {
    return id >= root.firstId && id < root.firstId + root.capacity
  }

  // Position within the monitor's range (1-16), or within its own block for a
  // visiting desktop.
  function slotOf(id) {
    return root.inRange(id) ? id - root.firstId + 1 : (id - 1) % root.slots + 1
  }

  function activeWorkspaceId() {
    return root.monitor && root.monitor.activeWorkspace ? root.monitor.activeWorkspace.id : -1
  }

  // Until Hyprland has written the file, the workspace a monitor shows is in
  // its own block.
  readonly property int block: {
    var block = root.blocks[root.monitorName]
    if (block !== undefined) return block
    var active = root.activeWorkspaceId()
    return active > 0 ? root.blockOf(active) : 0
  }

  readonly property var workspaceIds: Spaces.barWorkspaceIds(
    Hyprland.workspaces.values.map(item => ({ id: item.id, monitor: item.monitor?.name ?? "" })),
    root.monitorName, root.activeWorkspaceId(), root.capacity, root.block)

  function dispatch(expression) {
    Hyprland.dispatch(expression)
  }

  function focusWorkspace(id) {
    if (!root.workspaceIds.includes(id)) return
    if (root.inRange(id)) {
      root.dispatch("o.workspaces.focus(" + root.slotOf(id) + ", \"" + root.monitorName + "\")")
    } else {
      root.dispatch("hl.dsp.focus({ workspace = \"" + id + "\" })")
    }
  }

  // A wheel notch moves one entry along the row, and a touchpad adds up its
  // smaller deltas until they make a notch's worth.
  property real wheelAccumulator: 0

  function scrollWorkspaces(delta) {
    var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
    root.wheelAccumulator = wheel.remainder
    if (wheel.steps === 0) return

    // Holds at either end rather than wrapping, so a touchpad swipe that runs
    // long stops on the last workspace.
    var ids = root.workspaceIds
    var index = ids.indexOf(root.activeWorkspaceId())
    if (index === -1) return
    var target = ids[Util.clamp(index - wheel.steps, 0, ids.length - 1)]
    if (target !== ids[index]) root.focusWorkspace(target)
  }

  function cycleLayout() {
    const monitor = root.monitor && !root.monitor.focused ? root.monitorName : ""
    root.dispatch("function() if omarchy_spaces_cycle_layout then omarchy_spaces_cycle_layout("
                  + JSON.stringify(monitor) + ") end end")
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      // Quickshell credits every workspace switch to the focused monitor, as
      // the event doesn't say which one switched, and misses the workspace a
      // monitor falls back to when its own is moved away. Moving workspaces
      // between monitors switches the others, so ask Hyprland for the truth.
      // A workspace that changes number is only learned by asking too. Every
      // bar shares what Hyprland answers, so one asks after a plain switch.
      var switched = name === "workspacev2" && root.monitor !== null && root.monitor.focused
      if (switched && startMenu.open) startMenu.workspaceChanged(Number(String(event.data).split(",", 1)[0]))
      if (switched || name === "moveworkspacev2" || name === "changeworkspaceid") {
        Hyprland.refreshMonitors()
        Hyprland.refreshWorkspaces()
      }
    }
  }

  readonly property bool family: setting("spacesFamily", false)
  readonly property var favorites: ["omarchy-browser", "folio", "omawrite", "omacalc"]
    .map(identifier => DesktopEntries.byId(identifier)).filter(entry => !!entry)
  function close() { startMenu.open = false }
  Commons.Translations { id: startStrings; directory: Qt.resolvedUrl("i18n") }
  StartMenu {
    id: startMenu
    spaces: root.bar?.shell?.serviceFor(root.moduleName) ?? null
    owner: root.popoutOwner
    anchorItem: startButton
    bar: root.bar
    family: root.family
    strings: startStrings
    favorites: root.favorites
  }
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      if (event.name !== "custom" || !root.monitor?.focused || !root.bar || root.bar.sessionLocked) return
      const fields = String(event.data).split(" ")
      if (fields[0] === "spaces-menu" && ["start", "session", "options", "apps"].includes(fields[1]))
        startMenu.show(fields[1])
    }
  }

  readonly property real trailingGap: root.vertical ? 0 : Style.spaceReal(1.5)

  implicitWidth: grid.implicitWidth + trailingGap
  implicitHeight: grid.implicitHeight

  DesktopHighlight {
    width: Math.min(root.barSize, Style.space(20))
    inset: Style.space(4)
    duration: Style.duration(220)
    button: {
      const index = buttons.model.indexOf(root.activeWorkspaceId())
      return index >= 0 && index < buttons.count ? buttons.itemAt(index) : null
    }
  }

  GridLayout {
    id: grid
    anchors.fill: parent
    anchors.rightMargin: root.trailingGap
    columns: root.vertical ? 1 : root.workspaceIds.length + 3
    columnSpacing: root.vertical ? 0 : Style.space(1)
    rowSpacing: root.vertical ? Style.space(2) : 0

    WidgetButton {
      id: startButton
      bar: root.bar
      text: root.vertical ? "󰍜" : "󰍜  " + startMenu.label("start")
      tooltipText: startMenu.label("start") + (root.family ? "  ·  Super+R" : "")
      onPressed: button => startMenu.show(button === Qt.RightButton ? "options" : "start")
    }
    Loader {
      active: !Object.values(root.bar?.layoutConfig ?? {}).some(group =>
        Array.isArray(group) && group.some(item => item.id === root.moduleName && item.spacesTools === true))
      visible: active
      sourceComponent: BarTools { bar: root.bar; showSearch: root.family }
    }
    Repeater {
      id: buttons
      model: root.workspaceIds

      WidgetButton {
        required property int modelData

        readonly property bool occupied: Spaces.windowsForWorkspace(Hyprland.toplevels.values, modelData).length > 0
        readonly property var indicator: Spaces.barIndicator(slot, modelData, root.activeWorkspaceId())
        readonly property int slot: root.slotOf(modelData)
        readonly property bool firstGuest: !root.inRange(modelData) && index > 0 && root.inRange(root.workspaceIds[index - 1])
        required property int index

        // A gap sets visiting workspaces apart from the monitor's own.
        Layout.leftMargin: firstGuest && !root.vertical ? Style.space(6) : 0
        Layout.topMargin: firstGuest && root.vertical ? Style.space(6) : 0

        bar: root.bar
        text: indicator.label
        opacity: occupied || indicator.current ? 1 : 0.5
        horizontalMargin: 6
        verticalPadding: 6
        fixedWidth: root.vertical ? root.barSize : Style.space(20)
        fixedHeight: root.barSize

        onPressed: function() {
          root.close()
          if (indicator.current) root.cycleLayout()
          else root.focusWorkspace(modelData)
        }
        onWheelMoved: function(delta) { root.scrollWorkspaces(delta) }
      }
    }
    WidgetButton {
      bar: root.bar
      text: "+"
      fontSize: 19
      tooltipText: startMenu.label("add")
      onPressed: {
        root.close()
        root.dispatch(Spaces.addDesktopCommand(root.monitorName, ""))
      }
    }
  }
}
