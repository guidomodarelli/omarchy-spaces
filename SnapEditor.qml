import QtQuick
import QtQuick.Controls.Basic
import qs.Commons as Commons
import "lib/snap-layouts.mjs" as Layouts

Rectangle {
  id: editor
  required property var session
  readonly property var storage: session.storage
  readonly property var original: storage.saved[session.editing] ?? null
  property var zones: original?.zones ?? [Layouts.zone()]
  property var history: []
  property int selected: 0
  property bool deleting: false
  readonly property bool full: zones.length >= Layouts.maxZones
  readonly property bool repeated: storage.saved.some((entry, index) => index !== session.editing && entry.name === nameField.text.trim())
  readonly property bool canSave: !storage.writing && !!nameField.text.trim() && !repeated && Layouts.validZones(zones)
  readonly property string hint: storage.issue ? session.translate(storage.issue)
    : deleting ? session.translate("snap.deleteConfirm") : repeated ? session.translate("snap.duplicate")
    : !nameField.text.trim() ? session.translate("snap.required")
    : session.translate(zones.length < 2 ? "snap.hintStart" : "snap.hintMove")
  width: Math.min(698, (session.targetScreen?.width ?? 800) - 30)
  height: controls.y + controls.height + 18
  color: Commons.Color.background
  radius: 16
  border.color: Qt.alpha(Commons.Color.foreground, 0.3)

  function change(next) {
    if (next === zones) return
    history = history.concat([{ zones, selected }])
    zones = next
    deleting = false
  }
  function divide(axis) {
    change(Layouts.divide(zones, selected, axis))
  }
  function undo() {
    const previous = history[history.length - 1]
    if (!previous) return
    history = history.slice(0, -1)
    selected = previous.selected
    zones = previous.zones
    deleting = false
  }
  function save() {
    if (canSave) storage.update(session.editing, { name: nameField.text.trim(), zones })
  }
  function initialName() {
    if (original) return original.name
    for (let index = 1; index <= Layouts.maxSavedLayouts + 1; index++) {
      const suggestion = session.translate("snap.design").arg(index)
      if (!storage.saved.some(entry => entry.name === suggestion)) return suggestion
    }
    return ""
  }

  MouseArea { anchors.fill: parent }
  TextField {
    id: nameField
    anchors { left: parent.left; leftMargin: 20; right: parent.right; rightMargin: 20 }
    y: 18
    height: 40
    focus: true
    text: editor.initialName()
    maximumLength: Layouts.maxNameLength
    placeholderText: editor.session.translate("snap.name")
    Accessible.name: placeholderText
    font.pixelSize: 18
    font.weight: Font.DemiBold
    color: Commons.Color.foreground
    selectionColor: Commons.Color.accent
    selectedTextColor: Commons.Color.background
    selectByMouse: true
    enabled: !editor.storage.writing
    leftPadding: 12
    background: Rectangle {
      radius: 7
      color: Qt.alpha(Commons.Color.foreground, 0.06)
      border.width: nameField.activeFocus ? 2 : 1
      border.color: nameField.activeFocus ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground, 0.2)
    }
    onAccepted: editor.save()
    Component.onCompleted: selectAll()
  }
  Text {
    id: explanation
    anchors { top: nameField.bottom; topMargin: 10; left: nameField.left; right: nameField.right }
    text: editor.hint
    font.pixelSize: 14
    color: editor.storage.issue || editor.deleting || editor.repeated ? Commons.Color.urgent : Commons.Color.foreground
    textFormat: Text.PlainText
    wrapMode: Text.WordWrap
  }
  Item {
    id: canvas
    anchors { top: explanation.bottom; topMargin: 14; left: nameField.left; right: nameField.right }
    height: Math.max(110, Math.min(width * 0.55, (editor.session.targetScreen?.height ?? 740) - 270))
    enabled: !editor.storage.writing
    SnapDiagram {
      id: diagram
      anchors.fill: parent
      numbered: true
      gutter: 8
      selected: editor.selected
      zones: editor.zones
      label: editor.session.translate("snap.zone")
      onChosen: index => {
        editor.selected = index
        editor.deleting = false
        diagram.forceActiveFocus()
      }
      Keys.onPressed: event => {
        if (event.key === Qt.Key_Left || event.key === Qt.Key_Up)
          editor.selected = (editor.selected + zones.length - 1) % zones.length
        else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down)
          editor.selected = (editor.selected + 1) % zones.length
        else return
        event.accepted = true
      }
    }
    // Los delegados se mantienen durante el arrastre aunque cambien las zonas.
    Repeater {
      model: editor.zones.length * 2
      delegate: MouseArea {
        id: handle
        required property int index
        readonly property var tile: editor.zones[Math.floor(index / 2)]
        readonly property bool vertical: index % 2 === 0
        readonly property real boundary: vertical ? tile.x + tile.width : tile.y + tile.height
        property var before: null
        property real start: 0
        visible: boundary < Layouts.units
        hoverEnabled: true
        cursorShape: vertical ? Qt.SplitHCursor : Qt.SplitVCursor
        x: vertical ? canvas.width * boundary / Layouts.units - width / 2 : canvas.width * tile.x / Layouts.units + 5
        y: vertical ? canvas.height * tile.y / Layouts.units + 5 : canvas.height * boundary / Layouts.units - height / 2
        width: vertical ? 14 : canvas.width * tile.width / Layouts.units - 10
        height: vertical ? canvas.height * tile.height / Layouts.units - 10 : 14
        onPressed: {
          before = editor.zones
          start = boundary
          editor.deleting = false
        }
        onPositionChanged: mouse => {
          if (!pressed || !before) return
          const point = handle.mapToItem(canvas, mouse.x, mouse.y)
          const position = vertical ? point.x / canvas.width : point.y / canvas.height
          editor.zones = Layouts.moveDivider(before, vertical ? "x" : "y", start, position * Layouts.units)
        }
        onReleased: {
          if (before && before !== editor.zones)
            editor.history = editor.history.concat([{ zones: before, selected: editor.selected }])
          before = null
        }
        onCanceled: {
          if (before) editor.zones = before
          before = null
        }
        Rectangle {
          anchors.centerIn: parent
          width: handle.vertical ? 4 : Math.min(30, parent.width)
          height: handle.vertical ? Math.min(30, parent.height) : 4
          color: handle.containsMouse || handle.pressed ? Commons.Color.accent : Qt.alpha(Commons.Color.foreground, 0.55)
          radius: 2
        }
      }
    }
  }
  Row {
    id: toolbar
    anchors { top: canvas.bottom; topMargin: 12; horizontalCenter: parent.horizontalCenter }
    spacing: 8
    enabled: !editor.storage.writing
    SnapButton {
      text: editor.session.translate("snap.splitColumns")
      enabled: !editor.full && (editor.zones[editor.selected]?.width ?? 0) >= Layouts.minSpan * 2
      onClicked: editor.divide("x")
    }
    SnapButton {
      text: editor.session.translate("snap.splitRows")
      enabled: !editor.full && (editor.zones[editor.selected]?.height ?? 0) >= Layouts.minSpan * 2
      onClicked: editor.divide("y")
    }
    SnapButton {
      text: editor.session.translate("snap.undo")
      enabled: editor.history.length > 0
      onClicked: editor.undo()
    }
    SnapButton {
      text: editor.session.translate("snap.reset")
      enabled: editor.zones.length > 1
      onClicked: {
        editor.selected = 0
        editor.change([Layouts.zone()])
      }
    }
  }
  Item {
    id: controls
    anchors { top: toolbar.bottom; topMargin: 22; left: nameField.left; right: nameField.right }
    height: 32
    enabled: !editor.storage.writing
    SnapButton {
      visible: !!editor.original
      destructive: true
      text: editor.session.translate(editor.deleting ? "snap.deleteYes" : "snap.delete")
      onClicked: {
        if (editor.deleting) editor.storage.update(editor.session.editing, null)
        else editor.deleting = true
      }
    }
    Row {
      anchors.right: parent.right
      spacing: 9
      SnapButton {
        text: editor.session.translate(editor.deleting ? "snap.cancel" : "snap.back")
        onClicked: {
          if (editor.deleting) editor.deleting = false
          else editor.session.openPicker()
        }
      }
      SnapButton {
        primary: true
        visible: !editor.deleting
        enabled: editor.canSave
        text: editor.session.translate(editor.storage.writing ? "snap.saving" : "snap.save")
        onClicked: editor.save()
      }
    }
  }
}
