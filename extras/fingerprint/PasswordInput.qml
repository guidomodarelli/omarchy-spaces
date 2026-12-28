import QtQuick

TextInput {
    id: field
    property bool pending: false
    property bool requested: false
    property bool sent: false
    property bool retry: false
    signal switchToPassword()
    signal submit()
    signal cancel()

    // Enter puede llegar antes o después del pedido de contraseña de PAM.
    function passwordRequested() {
        requested = true
        if (sent) {
            pending = false
            retry = true
            sent = false
        }
        if (pending) respond()
    }

    function respond() {
        if (!length) {
            pending = false
            return
        }
        requested = false
        sent = true
        submit()
        clear()
    }

    clip: true
    verticalAlignment: TextInput.AlignVCenter
    horizontalAlignment: TextInput.AlignHCenter
    font.family: "Noto Sans"
    font.pixelSize: 21
    echoMode: TextInput.Password
    passwordCharacter: "\u2022"
    passwordMaskDelay: 0
    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
    cursorVisible: activeFocus && !readOnly && length > 0
    readOnly: pending
    onAccepted: {
        if (!length || pending) return
        retry = false
        pending = true
        if (requested) respond()
        else switchToPassword()
    }
    Keys.onEscapePressed: cancel()
    Keys.onPressed: event => {
        if (event.key === Qt.Key_C && (event.modifiers & Qt.ControlModifier)) {
            event.accepted = true
            cancel()
        }
    }
    onActiveFocusChanged: if (!activeFocus) clear()
}
