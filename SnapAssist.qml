import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Widgets
import QtQuick.Controls.Basic
import qs.Commons as Commons
import "lib/snap-groups.mjs" as Groups

Item {
  id: assist
  required property var session
  readonly property int columns: Math.max(1, Math.min(4, Math.ceil(Math.sqrt(session.candidates.length * width / Math.max(1, height) * 0.6)),
    session.candidates.length, Math.floor((width - 18) / 240)))
  readonly property bool compact: height < 300 || width < 310
  readonly property real padding: compact ? 10 : Math.min(34, width * 0.042)
  readonly property bool light: Commons.Color.background.hslLightness > 0.5
  readonly property color tint: light ? Qt.lighter(Commons.Color.background, 1.1) : Qt.darker(Commons.Color.background, 1.55)
  readonly property color ink: light ? Qt.darker(Commons.Color.foreground, 1.25) : Qt.lighter(Commons.Color.foreground, 1.12)
  readonly property int motion: Commons.Style.duration(135)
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

  Rectangle {
    anchors.fill: parent
    gradient: Gradient {
      GradientStop { position: 0; color: Qt.alpha(assist.tint, 0.34) }
      GradientStop { position: 0.37; color: Qt.alpha(assist.tint, 0.64) }
      GradientStop { position: 0.66; color: Qt.alpha(assist.tint, 0.66) }
      GradientStop { position: 1; color: Qt.alpha(assist.tint, 0.40) }
    }
  }
  Text {
    id: heading
    anchors { bottom: grid.top; bottomMargin: assist.compact ? 4 : 18; horizontalCenter: parent.horizontalCenter }
    width: parent.width - 2 * assist.padding
    height: assist.compact ? 20 : 32
    text: assist.session.translate("snap.next")
    color: assist.ink
    font.weight: Font.DemiBold
    font.pixelSize: assist.compact ? 14 : 20
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
  }
  Button {
    id: dismiss
    anchors { top: grid.bottom; topMargin: assist.compact ? 2 : 12; horizontalCenter: parent.horizontalCenter }
    height: assist.compact ? 24 : 34
    horizontalPadding: 14
    background: null
    hoverEnabled: true
    contentItem: Text {
      text: dismiss.text
      color: assist.ink
      opacity: dismiss.hovered || dismiss.visualFocus ? 1 : 0.84
      font.pixelSize: assist.compact ? 12 : 14
      font.underline: dismiss.visualFocus
      horizontalAlignment: Text.AlignHCenter
      verticalAlignment: Text.AlignVCenter
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    text: assist.session.translate(assist.compact ? "snap.escape" : "snap.done")
    onClicked: assist.session.cancel()
  }
  GridView {
    id: grid
    readonly property real availableHeight: Math.max(1, assist.height - (assist.compact ? 60 : 124))
    readonly property int rows: Math.max(1, Math.ceil(count / assist.columns))
    anchors.centerIn: parent
    width: Math.max(1, Math.min(parent.width - 2 * assist.padding, 480 * assist.columns))
    height: Math.min(availableHeight, rows * cellHeight)
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    cellWidth: Math.max(1, Math.floor(width / assist.columns))
    cellHeight: Math.min(availableHeight, Math.max(106, Math.min(availableHeight / Math.min(rows, 2), cellWidth * 0.69 + 52)))
    model: ScriptModel { values: assist.session.candidates }
    currentIndex: 0
    ScrollBar.vertical: ScrollBar { policy: grid.contentHeight > grid.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

    delegate: Item {
      id: option
      required property var modelData
      required property int index
      width: grid.cellWidth
      height: grid.cellHeight
      transform: Translate {
        x: option.index >= (grid.rows - 1) * assist.columns
          ? Math.round((grid.rows * assist.columns - grid.count) * grid.cellWidth / 2) : 0
      }
      readonly property bool selected: GridView.isCurrentItem
      Accessible.role: Accessible.Button
      Accessible.name: caption.text
      Accessible.onPressAction: assist.choose(modelData)
      Accessible.selected: selected
      Item {
        id: thumbnail
        anchors { top: parent.top; left: parent.left; right: parent.right; bottom: caption.top; margins: assist.compact ? 6 : 15 }
        readonly property real ratio: capture.sourceSize.height > 0 && capture.sourceSize.width > 0
          ? capture.sourceSize.width / capture.sourceSize.height : 1
        scale: option.selected ? 1 : 0.95
        Behavior on scale { NumberAnimation { duration: assist.motion; easing.type: Easing.OutCubic } }
        RectangularShadow {
          anchors.fill: image
          visible: capture.hasContent
          radius: image.radius
          blur: 16
          offset: Qt.vector2d(0, 4)
          color: Qt.rgba(0, 0, 0, 0.32)
        }
        ClippingRectangle {
          id: image
          anchors.centerIn: parent
          width: Math.max(1, Math.round(Math.min(parent.width, parent.height * thumbnail.ratio)))
          height: Math.max(1, Math.round(Math.min(parent.height, parent.width / thumbnail.ratio)))
          color: "transparent"
          radius: assist.compact ? 5 : 9
          WindowCapture {
            id: capture
            anchors.fill: parent
            windowHandle: option.modelData?.wayland ?? null
            constraintSize: Qt.size(Math.max(1, Math.ceil(thumbnail.width * 1.5)), Math.max(1, Math.ceil(thumbnail.height * 1.5)))
          }
        }
      }
      Text {
        visible: !capture.hasContent
        anchors.centerIn: thumbnail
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
        color: assist.ink
        font.weight: option.selected ? Font.DemiBold : Font.Medium
        textFormat: Text.PlainText
        elide: Text.ElideMiddle
        font.pixelSize: assist.compact ? 12 : 14
      }
      Rectangle {
        anchors { top: caption.bottom; topMargin: 5; horizontalCenter: caption.horizontalCenter }
        width: 26
        height: 3
        radius: height / 2
        color: Commons.Color.accent
        opacity: option.selected ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: assist.motion } }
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
