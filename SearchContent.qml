pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import Quickshell
import Quickshell.Hyprland
import qs.Commons as Commons
import "lib/search.mjs" as Search
import "lib/calculator.mjs" as Calculator

Item {
  id: root
  required property var panel
  readonly property alias field: input
  readonly property string query: panel.open ? input.text.trim() : ""
  readonly property var catalog: panel.open
    ? Search.catalog(DesktopEntries.applications.values, Hyprland.toplevels.values, key => panel.label(key)) : []
  readonly property var immediate: {
    const matches = Search.find(catalog, query)
    const calculation = Calculator.calculate(query)
    if (calculation !== null)
      matches.unshift({ kind: "calculation", name: String(calculation).replace(".", Commons.I18n.decimal) })
    return matches
  }
  readonly property var results: immediate.concat(files.matches)
  readonly property int rowHeight: Commons.Style.space(46)
  property string selectedId: ""
  readonly property int selection: selectedId ? results.findIndex(item => Search.identity(item) === selectedId) : 0
  property bool openFailed: false
  implicitHeight: header.height + (query ? Commons.Style.space(10)
    + Math.min(7, results.length) * rowHeight + message.height : 0)

  function label(key) { return panel.strings.t("search." + key) }
  function describe(item) {
    if (!item.parent) return label(item.kind)
    const parts = item.parent.split("/")
    const folder = ({ Documents: "documents", Downloads: "downloads", Pictures: "pictures",
                      Desktop: "desktop", Music: "music", Videos: "videos" })[parts[0]]
    if (typeof folder === "string") parts[0] = panel.label(folder)
    return parts.join("/")
  }
  function reset() {
    input.clear()
    selectedId = ""
    openFailed = false
  }
  function move(step) {
    if (!results.length) return
    const index = Math.max(0, Math.min(selection + step, results.length - 1))
    selectedId = Search.identity(results[index])
    revealSelection()
  }
  function revealSelection() {
    if (panel.open && selectedId && selection >= 0) list.positionViewAtIndex(selection, ListView.Contain)
  }
  onQueryChanged: {
    selectedId = ""
    openFailed = false
    list.positionViewAtBeginning()
  }
  onResultsChanged: {
    if (!selectedId) return
    if (selection < 0) {
      selectedId = ""
      list.positionViewAtBeginning()
    } else Qt.callLater(revealSelection)
  }

  FileSearch {
    id: files
    script: root.panel.scripts + "search_files.py"
    query: root.query
  }
  Item {
    id: header
    width: parent.width
    height: Commons.Style.space(46)
    Text {
      id: magnifier
      width: Commons.Style.space(48)
      anchors { left: parent.left; verticalCenter: parent.verticalCenter }
      horizontalAlignment: Text.AlignHCenter
      font.family: Commons.Style.font.family
      font.pixelSize: Commons.Style.space(23)
      textFormat: Text.PlainText
      text: ""
      color: Commons.Color.popups.text
    }
    TextInput {
      id: input
      anchors { left: parent.left; right: parent.right; margins: magnifier.width + Commons.Style.space(5) }
      height: parent.height
      verticalAlignment: TextInput.AlignVCenter
      font.family: "sans-serif"
      font.pixelSize: Commons.Style.space(22)
      maximumLength: 100
      color: Commons.Color.popups.text
      clip: true
      selectByMouse: true
      Accessible.name: root.label("placeholder")
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width
        visible: !input.text && !input.preeditText
        textFormat: Text.PlainText
        text: input.Accessible.name
        color: input.color
        opacity: 0.84
        font: input.font
        elide: Text.ElideRight
      }
      Keys.onEscapePressed: root.panel.close()
      Keys.onDownPressed: root.move(1)
      Keys.onUpPressed: root.move(-1)
      onAccepted: root.panel.activate(root.results[root.selection])
    }
    Rectangle {
      id: dismiss
      anchors { right: parent.right; rightMargin: (magnifier.width - width) / 2; verticalCenter: parent.verticalCenter }
      width: Commons.Style.space(32)
      height: width
      radius: width / 2
      color: closePointer.containsMouse ? Commons.Style.selectedFill : Commons.Style.hoverFill
      Accessible.role: Accessible.Button
      Accessible.name: root.label("close")
      Accessible.onPressAction: root.panel.close()
      Text {
        anchors.centerIn: parent
        textFormat: Text.PlainText
        text: "×"
        font.family: "sans-serif"
        font.pixelSize: Commons.Style.space(20)
        color: Commons.Color.popups.text
      }
      MouseArea {
        id: closePointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.panel.close()
      }
    }
    Rectangle {
      anchors { bottom: parent.bottom; bottomMargin: -Commons.Style.space(4) }
      visible: !!root.query
      width: parent.width
      height: 1
      color: Commons.Style.selectedFill
    }
  }
  ListView {
    id: list
    anchors { top: header.bottom; topMargin: Commons.Style.space(10); bottom: message.top }
    width: parent.width
    clip: true
    model: root.results
    boundsBehavior: Flickable.StopAtBounds
    Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
    delegate: SearchResult {
      required property int index
      required property var modelData
      width: list.width - (list.contentHeight > list.height ? Commons.Style.space(9) : 0)
      height: root.rowHeight
      result: modelData
      hint: root.describe(modelData)
      glyph: root.panel.icons[modelData.key] || ({ calculation: "", window: "󰖲", folder: "", file: "󰈙" })[modelData.kind] || "󰀻"
      selected: root.selection === index
      onPointed: root.selectedId = Search.identity(modelData)
      onTriggered: root.panel.activate(modelData)
    }
  }
  Text {
    id: message
    anchors.bottom: parent.bottom
    width: parent.width
    height: text ? root.rowHeight : 0
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    elide: Text.ElideRight
    color: Commons.Color.popups.text
    font.family: "sans-serif"
    font.pixelSize: Commons.Style.space(14)
    textFormat: Text.PlainText
    text: !root.query ? "" : root.openFailed ? root.label("openFailed") : files.failed ? root.label("fileError")
      : root.results.length ? "" : root.label(files.busy ? "busy" : "empty")
  }
}
