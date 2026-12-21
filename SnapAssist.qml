import QtQuick
import Quickshell
import QtQuick.Controls.Basic
import qs.Commons as Commons
import "lib/snap-groups.mjs" as Groups

Rectangle {
  id: assist
  required property var session
  readonly property int columns: Math.max(1, Math.min(4, Math.ceil(Math.sqrt(session.candidates.length * width / Math.max(1, height) * 0.6)),
    session.candidates.length, Math.floor((width - 18) / 240)))
  readonly property bool compact: height < 300 || width < 310
  readonly property real padding: compact ? 8 : 16
  color: Qt.alpha(Commons.Color.background, 0.96)
  border.color: Commons.Color.accent
  border.width: 2
  radius: 12
  clip: true

  function choose(window) {
    session.place(session.layout, session.zoneIndex, Groups.addressOf(window))
  }

  function navigate(key) {
    if (key === Qt.Key_Return || key === Qt.Key_Enter || key === Qt.Key_Space) {
      if (grid.currentItem) choose(grid.currentItem.modelData)
      return true
    }
    const count = grid.count
    if (!count) return false
    let step = 0
    if (key === Qt.Key_Left || key === Qt.Key_Backtab) step = -1
    else if (key === Qt.Key_Right || key === Qt.Key_Tab) step = 1
    else if (key === Qt.Key_Up) step = -columns
    else if (key === Qt.Key_Down) step = columns
    else return false
    grid.currentIndex = (grid.currentIndex + count + step % count) % count
    grid.positionViewAtIndex(grid.currentIndex, GridView.Contain)
    return true
  }

  MouseArea { anchors.fill: parent }
  Text {
    id: heading
    anchors { top: parent.top; left: parent.left; leftMargin: assist.padding + 6; topMargin: assist.padding; right: dismiss.left; rightMargin: 5 }
    height: 32
    text: assist.session.translate("snap.next")
    color: Commons.Color.foreground
    font.weight: Font.DemiBold
    font.pixelSize: assist.compact ? 14 : 18
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }
  SnapButton {
    id: dismiss
    anchors { top: heading.top; right: parent.right; rightMargin: assist.padding }
    text: assist.session.translate(assist.compact ? "snap.escape" : "snap.done")
    onClicked: assist.session.cancel()
  }
  GridView {
    id: grid
    readonly property real availableHeight: Math.max(1, assist.height - heading.y - heading.height - assist.padding - 8)
    readonly property int rows: Math.max(1, Math.ceil(count / assist.columns))
    anchors.horizontalCenter: parent.horizontalCenter
    width: Math.min(parent.width - 2 * assist.padding, 520 * assist.columns)
    height: Math.min(availableHeight, rows * cellHeight)
    y: heading.y + heading.height + 8 + (availableHeight - height) / 2
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    cellWidth: Math.floor(width / assist.columns)
    cellHeight: Math.max(82, Math.min(availableHeight / Math.min(rows, 2), cellWidth * 0.75 + 34))
    model: ScriptModel { values: assist.session.candidates }
    currentIndex: 0
    ScrollBar.vertical: ScrollBar { policy: grid.contentHeight > grid.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

    delegate: Item {
      id: option
      required property var modelData
      required property int index
      width: grid.cellWidth
      height: grid.cellHeight
      readonly property bool selected: GridView.isCurrentItem
      Accessible.role: Accessible.Button
      Accessible.name: caption.text
      Accessible.onPressAction: assist.choose(modelData)
      Rectangle {
        anchors { fill: parent; margins: 4 }
        color: Qt.alpha(Commons.Color.accent, option.selected ? 0.17 : 0)
        border.color: Commons.Color.accent
        border.width: option.selected ? 2 : 0
        radius: 9
      }
      WindowCapture {
        id: capture
        anchors { top: parent.top; left: parent.left; right: parent.right; bottom: caption.top; margins: 12; bottomMargin: 2 }
        windowHandle: option.modelData?.wayland ?? null
        constraintSize: Qt.size(Math.ceil(width * 1.5), Math.ceil(height * 1.5))
      }
      Text {
        visible: !capture.hasContent
        anchors.centerIn: capture
        text: String(option.index + 1)
        color: Commons.Color.accent
        font.pixelSize: 22
        textFormat: Text.PlainText
      }
      Text {
        id: caption
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 14 }
        horizontalAlignment: Text.AlignHCenter
        text: option.modelData?.title || option.modelData?.lastIpcObject?.class || assist.session.translate("window.untitled")
        color: Commons.Color.foreground
        textFormat: Text.PlainText
        elide: Text.ElideMiddle
        font.pixelSize: 13
      }
      MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onPositionChanged: grid.currentIndex = option.index
        onClicked: assist.choose(option.modelData)
      }
    }
  }
}
