import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import qs.Commons as Commons
import "lib/snap-groups.mjs" as Groups
import "lib/snap-layouts.mjs" as Layouts
import "lib/snap-dividers.mjs" as Dividers
import "lib/snap-adjust.mjs" as Adjust

// El separador solo recibe eventos en la franja del tirador. La superficie
// permanece fija en el eje del movimiento para medir el recorrido incluso
// cuando el compositor todavía no terminó de redimensionar las ventanas.
Item {
  id: root
  required property var session
  required property bool suspended
  readonly property var activeWindow: Hyprland.activeToplevel
  readonly property string address: Groups.addressOf(activeWindow)
  readonly property var group: !suspended && address ? session.groups.find(candidate =>
    candidate.workspaceId === activeWindow?.workspace?.id
    && candidate.members.some(member => member.address === address)) ?? null : null
  readonly property var monitor: group ? Quickshell.screens.find(screen => screen.name === group.screen) ?? null : null
  readonly property var handles: monitor ? Dividers.dividersFor(group) : []
  property string coverageAddress: ""
  property var covers: []

  function updateCoverage(parts) {
    const frames = []
    for (let index = 3; index < parts.length; index += 4) {
      const values = parts.slice(index, index + 4).map(Number)
      if (values.length !== 4 || !values.every(Number.isFinite)) return
      frames.push({ x: values[0], y: values[1], width: values[2], height: values[3] })
    }
    covers = frames
    coverageAddress = parts[2].replace(/^0x/, "")
  }

  property var pending: null
  property var queued: null
  property var gesture: null

  onGroupChanged: if (!group || (gesture && gesture.group.members !== group.members)) {
    gesture = null
    queued = null
  }

  function begin(handle, position) {
    if (!group || !handle) return
    gesture = { group, handle, position }
  }

  function move(position) {
    if (!gesture) return
    const panes = Dividers.resizedPanes(gesture.group, gesture.handle, position - gesture.position)
    request(panes)
  }

  // El doble clic deja el borde donde lo ubica el diseño. Anular el gesto
  // evita que la liberación del segundo clic vuelva al punto de partida.
  function restore(handle) {
    gesture = null
    if (group && handle) request(Adjust.restoredPanes(group, handle))
  }

  // Un lote en vuelo y solo el destino más reciente. Un giro del ratón no
  // debe reproducir a continuación todos los tamaños que ya dejó atrás.
  function request(panes) {
    if (!group || !monitor) return
    if (pending) {
      queued = panes
      return
    }
    if (panes.every((pane, index) => {
      const current = group.panes[index]
      return pane.x === current.x && pane.y === current.y && pane.width === current.width && pane.height === current.height
    })) return
    const boxes = panes.map(pane => Layouts.insetBox(group.area, pane))
    const command = session.placement(group.members, boxes, monitor, group.workspaceId, "resize", false)
    if (!command) {
      console.warn("Spaces.snap operación=redimensionar motivo=geometría_inválida escritorio=" + group.workspaceId)
      return
    }
    pending = { sequence: session.sequence, group, panes }
    timeout.restart()
    Hyprland.dispatch(command)
  }

  function confirmed(sequence, accepted) {
    if (!pending || sequence !== pending.sequence) return false
    timeout.stop()
    const operation = pending
    pending = null
    if (accepted && session.groups.includes(operation.group)) {
      session.groups = session.groups.map(candidate => candidate === operation.group
        ? Object.assign({}, candidate, { panes: operation.panes }) : candidate)
    }
    const next = queued
    queued = null
    if (next && group?.members === operation.group.members) request(next)
    return true
  }

  Timer {
    id: timeout
    interval: 1200
    onTriggered: {
      if (!root.pending) return
      console.warn("Spaces.snap operación=redimensionar dependencia=Hyprland motivo=sin_confirmación solicitud=" + root.pending.sequence)
      root.session.groups = root.session.groups.filter(candidate => candidate !== root.pending.group)
      root.pending = null
    }
  }

  Variants {
    model: root.handles.map(handle => handle.id)
    delegate: Component {
      PanelWindow {
        id: panel
        required property string modelData
        readonly property var handle: root.handles.find(item => item.id === modelData) ?? null
        readonly property bool vertical: handle?.axis === "x"
        readonly property var box: handle ? Dividers.hitBox(handle) : null
        readonly property int reach: box ? (vertical ? box.height : box.width) : 0
        readonly property int origin: box ? (vertical ? box.y : box.x) : 0
        visible: !!box && !!root.monitor && root.coverageAddress === root.address
          && !Dividers.covered(box, root.covers)
        screen: root.monitor
        anchors { top: true; left: true; right: vertical; bottom: !vertical }
        margins.top: vertical ? origin : 0
        margins.left: vertical ? 0 : origin
        implicitWidth: vertical ? 1 : reach
        implicitHeight: vertical ? reach : 1
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        WlrLayershell.namespace: "omarchy-spaces-divider"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region { item: pointer }

        MouseArea {
          id: pointer
          readonly property bool highlighted: containsMouse || pressed
          width: panel.box?.width ?? 0
          height: panel.box?.height ?? 0
          x: panel.vertical ? (panel.box?.x ?? 0) : 0
          y: panel.vertical ? 0 : (panel.box?.y ?? 0)
          preventStealing: true
          hoverEnabled: true
          cursorShape: panel.vertical ? Qt.SplitHCursor : Qt.SplitVCursor
          function position(mouse) { return panel.vertical ? x + mouse.x : y + mouse.y }
          onPressed: mouse => root.begin(panel.handle, position(mouse))
          onPositionChanged: mouse => { if (pressed) root.move(position(mouse)) }
          onReleased: mouse => {
            root.move(position(mouse))
            root.gesture = null
          }
          onCanceled: root.gesture = null
          onDoubleClicked: root.restore(panel.handle)

          Rectangle {
            anchors.centerIn: parent
            property real length: Math.min(panel.reach, pointer.highlighted ? 84 : 48)
            readonly property int thickness: pointer.highlighted ? 8 : 6
            width: panel.vertical ? thickness : length
            height: panel.vertical ? length : thickness
            radius: thickness / 2
            color: pointer.highlighted ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground, 0.77)
            border.width: 1
            border.color: Qt.alpha(Commons.Color.background, 0.8)
            Behavior on length { NumberAnimation { duration: Commons.Style.duration(110); easing.type: Easing.OutCubic } }
          }
        }
      }
    }
  }
}
