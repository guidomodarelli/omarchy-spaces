import QtQuick
import Quickshell
import Quickshell.Io

// Solo la validación iniciada por esta ventana recibe la contraseña por su entrada estándar.
// El comando del usuario se ejecuta después, con la terminal original y sudo -n.
Fingerprint {
    id: auth
    interactive: true
    visible: false
    property bool cancelled: false
    readonly property string prompt: "Contraseña de sudo"
    readonly property int interruptSignal: 2

    Connections {
        target: auth.input
        function onSwitchToPassword() {
            // SIGINT durante pam_fprintd hace que sudo continúe con la contraseña.
            if (validation.running) validation.signal(auth.interruptSignal)
        }
        function onSubmit() {
            if (validation.running) validation.write(auth.input.text + "\n")
        }
        function onCancel() {
            auth.cancelled = true
            auth.input.clear()
            validation.running = false
            Qt.exit(1)
        }
    }
    onVisibleChanged: if (visible) input.forceActiveFocus()

    // No mostrar el aviso si la autorización de esta terminal sigue vigente.
    Timer {
        interval: 180
        running: true
        onTriggered: if (validation.running) auth.visible = true
    }
    Process {
        id: validation
        command: ["/usr/bin/sudo", "-S", "-p", auth.prompt + "\n", "-v"]
        stdinEnabled: true
        running: true
        stderr: SplitParser {
            onRead: line => {
                if (line !== auth.prompt) return
                auth.passwordOnly = true
                auth.input.passwordRequested()
            }
        }
        onExited: (code, status) => {
            auth.input.clear()
            const success = !auth.cancelled && status === 0 && code === 0
            if (!success && !auth.cancelled)
                console.error("sudo -v no pudo validar la sesión (código " + code + "). Revisá el estado de PAM con faillock.")
            Qt.exit(success ? 0 : 1)
        }
    }
}
