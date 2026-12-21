pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs.Commons as Commons

// Esta capa nunca toma el teclado ni cambia el foco. La ventana real y las
// demás conservan sus posiciones hasta que Hyprland confirma la selección.
PanelWindow {
  id: preview
  required property var candidate
  required property bool confirming
  required property var windows
  required property var geometryOf
  property alias decoration: frameStyle.fields
  property PreviewFade front: null
  readonly property var area: geometryOf(candidate)
  readonly property int fadeDuration: Commons.Style.duration(155)
  readonly property int captureTimeout: 160
  readonly property real selectionOpacity: front?.opacity ?? 0
  readonly property alias desktopScale: motion.desktopScale
  readonly property alias zooming: motion.zooming
  readonly property alias returning: motion.returning
  readonly property alias returnDuration: motion.returnDuration
  readonly property bool desktopCaptured: desktopCapture.hasContent
  readonly property bool ready: visible && presented && !!front?.available
  readonly property bool capturesReady: desktopCaptured && !!front?.available
  property bool presented: false
  property bool useLiveDesktop: false
  readonly property int outlineWidth: Math.max(4, frameStyle.borderSize + 2)
  readonly property color highlight: Qt.lighter(Commons.Color.accent, 1.24)
  readonly property int barHeight: frameStyle.heightFor(candidate?.lastIpcObject)
  WindowFrameStyle { id: frameStyle }

  signal chosen()
  signal returned()
  signal dismissed()
  signal closeRequested()

  visible: !!candidate
  anchors { top: true; bottom: true; left: true; right: true }
  color: "transparent"
  // La ventana real acepta clics y escritura desde la confirmación.
  mask: Region { item: preview.confirming ? null : hitArea }
  exclusionMode: ExclusionMode.Ignore
  WlrLayershell.layer: WlrLayer.Overlay
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
  WlrLayershell.namespace: "omarchy-spaces-preview"

  // Capturar el escritorio antes de dibujar la capa evita que se copie a
  // sí misma. La entrada se hace una vez, aunque se avance durante el zoom.
  function present() {
    if (!visible || presented) return
    useLiveDesktop = !desktopCaptured
    presented = true
    if (desktopCaptured) motion.present()
  }

  function finish() {
    if (presented && desktopCaptured && !useLiveDesktop) motion.finish()
    else returned()
  }

  function resume() {
    if (returning) motion.present()
  }
  onCapturesReadyChanged: if (capturesReady) present()
  onVisibleChanged: {
    motion.reset()
    presented = false
    if (!visible) front = null
    useLiveDesktop = false
    if (visible && capturesReady) present()
  }
  // Sin permiso de captura, el escritorio real sigue visible debajo.
  Timer {
    interval: preview.captureTimeout
    running: preview.visible && !preview.presented
    onTriggered: preview.present()
  }
  MouseArea { id: hitArea; anchors.fill: parent; onClicked: preview.dismissed() }
  PreviewMotion {
    id: motion
    anchors.fill: parent
    color: preview.presented && preview.desktopCaptured ? Qt.darker(Commons.Color.background, 2.2) : "transparent"
    entryDuration: Commons.Style.duration(250)
    returnDuration: Commons.Style.duration(180)
    onFinished: preview.returned()
  }

  Item {
    id: desktop
    parent: motion
    anchors.fill: parent
    scale: preview.desktopScale
    visible: preview.presented
    ClippingRectangle {
      anchors.fill: parent
      color: "transparent"
      radius: frameStyle.rounding
      contentUnderBorder: true
      border.width: 1
      border.color: Qt.alpha(Commons.Color.accent, 1 - motion.progress)
      ScreencopyView {
        id: desktopCapture
        anchors.fill: parent
        live: false
        captureSource: preview.visible && !preview.useLiveDesktop ? preview.screen : null
      }
      Rectangle {
        anchors.fill: parent
        color: "black"
        opacity: preview.presented && !preview.confirming ? 0.46 : 0
        Behavior on opacity { NumberAnimation { duration: preview.fadeDuration; easing.type: Easing.OutQuad } }
      }
    }
    Repeater {
      model: preview.visible ? preview.windows : []
      delegate: PreviewFade {
        id: option
        required property var modelData
        readonly property var details: modelData?.lastIpcObject
        readonly property var area: preview.geometryOf(modelData)
        readonly property int barHeight: frameStyle.heightFor(details)
        readonly property string appId: details?.class ?? ""
        readonly property string title: modelData?.title || appId
        readonly property string iconName: active && barHeight && appId ? DesktopEntries.heuristicLookup(appId)?.icon ?? "" : ""

        anchors.fill: parent
        selected: modelData === preview.candidate
        highlighted: preview.front === option
        presented: preview.presented
        duration: preview.fadeDuration
        captureTimeout: preview.captureTimeout
        onPrepared: preview.front = option

        sourceComponent: Item {
          readonly property bool captured: capture.hasContent
          Item {
            id: canvas
            // El halo y el contenido se funden como una sola imagen, con
            // espacio suficiente para que la textura no recorte el borde.
            readonly property int padding: preview.outlineWidth + glow.blur
            x: (option.area?.x ?? 0) - padding
            y: (option.area?.y ?? 0) - option.barHeight - padding
            width: (option.area?.width ?? 0) + padding * 2
            height: (option.area?.height ?? 0) + option.barHeight + padding * 2
            visible: !!option.area
            layer.enabled: option.opacity > 0 && option.opacity < 1
            Item {
              anchors { fill: parent; margins: canvas.padding }
              MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: preview.chosen()
              }
              // El contorno queda fuera del recorte para distinguir también una
              // ventana maximizada que llega a los cuatro bordes del escritorio.
              RectangularShadow {
                id: glow
                anchors.fill: outline
                radius: outline.radius
                blur: 26
                color: Qt.alpha(preview.highlight, 0.5 * (1 - motion.progress))
              }
              Rectangle {
                id: outline
                anchors { fill: parent; margins: -preview.outlineWidth }
                radius: frameStyle.rounding + preview.outlineWidth
                color: "transparent"
                border.color: preview.highlight
                border.width: preview.outlineWidth
              }
              WindowTitlebar {
                width: parent.width
                height: option.barHeight
                topLeftRadius: frameStyle.rounding
                topRightRadius: frameStyle.rounding
                color: frameStyle.titlebarColor
                textColor: frameStyle.textColor
                title: option.title
                closeEnabled: option.selected && !preview.confirming
                onCloseRequested: preview.closeRequested()
                iconSource: option.iconName ? Quickshell.iconPath(option.iconName, true) : ""
              }
              ClippingRectangle {
                y: option.barHeight
                width: parent.width
                height: parent.height - y
                color: "transparent"
                radius: frameStyle.rounding
                WindowCapture {
                  id: capture
                  anchors.fill: parent
                  windowHandle: option.modelData?.wayland ?? null
                  constraintSize: Qt.size(Math.max(1, width), Math.max(1, height))
                }
              }
            }
          }
          // Si la ventana no tiene decoración, el título permite identificarla
          // incluso mientras se recibe su primera imagen.
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            readonly property real frameTop: canvas.y + canvas.padding
            y: frameTop > height + 12 ? frameTop - height - 6 : 10
            width: Math.min(parent.width * 0.8, label.implicitWidth + 24)
            height: label.implicitHeight + 12
            radius: 6
            color: Commons.Color.background
            visible: (!option.barHeight || !option.area) && label.text.length > 0
            Text {
              id: label
              anchors.centerIn: parent
              width: Math.max(0, parent.width - 24)
              text: option.title
              textFormat: Text.PlainText
              elide: Text.ElideRight
              color: Commons.Color.foreground
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.title
            }
          }
        }
      }
    }
  }
}
