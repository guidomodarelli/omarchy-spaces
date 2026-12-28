import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: overlay
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "sudo-fingerprint"
    WlrLayershell.layer: WlrLayer.Overlay
    property bool interactive: false
    property bool passwordOnly: false
    property alias input: password
    WlrLayershell.keyboardFocus: interactive ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    mask: Region {
        width: overlay.interactive ? overlay.width : 0
        height: overlay.interactive ? overlay.height : 0
    }

    readonly property color accent: Quickshell.env("PANEL_ACCENT") || "#81a1c1"
    readonly property color ink: Quickshell.env("PANEL_FOREGROUND") || "#d8dee9"
    readonly property color base: Quickshell.env("PANEL_BACKGROUND") || "#2e3440"
    color: Qt.alpha(base, 0.46)

    // El velo mantiene el contraste si el compositor tiene el desenfoque apagado.
    Canvas {
        anchors.centerIn: parent
        width: 960
        height: width
        onPaint: {
            const context = getContext("2d")
            const radius = width / 2
            const veil = context.createRadialGradient(radius, radius, 0, radius, radius, radius)
            veil.addColorStop(0, Qt.alpha(overlay.base, 0.94))
            veil.addColorStop(0.34, Qt.alpha(overlay.base, 0.83))
            veil.addColorStop(1, Qt.alpha(overlay.base, 0))
            context.fillStyle = veil
            context.fillRect(0, 0, width, height)
        }
    }

    Column {
        anchors.centerIn: parent
        spacing: 12
        opacity: 0
        NumberAnimation on opacity { from: 0; to: 1; duration: 240; easing.type: Easing.OutCubic }

        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 112
            height: 126
            Canvas {
                anchors.centerIn: parent
                width: 290
                height: width
                onPaint: {
                    const context = getContext("2d")
                    const radius = width / 2
                    const glow = context.createRadialGradient(radius, radius, 0, radius, radius, radius)
                    glow.addColorStop(0, Qt.alpha(overlay.accent, 0.4))
                    glow.addColorStop(1, Qt.alpha(overlay.accent, 0))
                    context.fillStyle = glow
                    context.fillRect(0, 0, width, height)
                }
                SequentialAnimation on opacity {
                    loops: Animation.Infinite
                    NumberAnimation { from: 0.35; to: 1; duration: 1400; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 0.35; duration: 1400; easing.type: Easing.InOutSine }
                }
            }
            Text {
                anchors.centerIn: parent
                text: "\udb80\ude37"
                font.family: "JetBrainsMono Nerd Font"
                font.pixelSize: 110
                color: Qt.tint(overlay.accent, Qt.alpha(overlay.ink, 0.52))
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: overlay.passwordOnly ? "Ingresá tu contraseña" :
                  overlay.interactive ? "Usá tu huella o contraseña" : "Apoyá el dedo en el lector"
            font.family: "Noto Sans"
            font.pixelSize: 26
            font.weight: Font.Medium
            color: overlay.ink
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: Quickshell.env("PANEL_COMMAND")
            textFormat: Text.PlainText
            width: Math.min(420, overlay.width - 32)
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            font.family: "monospace"
            font.pixelSize: 16
            color: Qt.tint(overlay.accent, Qt.alpha(overlay.ink, 0.35))
        }
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: overlay.interactive
            width: Math.min(320, overlay.width - 48)
            height: 66

            PasswordInput {
                id: password
                anchors.fill: parent
                anchors.topMargin: 12
                focus: overlay.interactive
                enabled: overlay.interactive
                color: overlay.ink
            }
            Text {
                anchors.centerIn: password
                visible: !password.length
                text: password.pending ? "Verificando…" : "Contraseña"
                font.family: "Noto Sans"
                font.pixelSize: 17
                color: Qt.alpha(overlay.ink, 0.84)
                Rectangle {
                    anchors.right: parent.left
                    anchors.rightMargin: 5
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: 21
                    color: overlay.accent
                    visible: password.activeFocus && !password.pending
                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        NumberAnimation { from: 1; to: 0.2; duration: 540 }
                        NumberAnimation { to: 1; duration: 540 }
                    }
                }
            }
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: overlay.accent
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            topPadding: overlay.interactive ? 4 : 16
            text: !overlay.interactive ? "Ctrl+C  ·  Usar contraseña en la terminal" :
                  password.retry ? "Volvé a intentarlo" : "Enter para confirmar   ·   Esc para cancelar"
            font.family: "Noto Sans"
            font.pixelSize: 14
            color: Qt.alpha(overlay.ink, 0.82)
        }
    }
}
