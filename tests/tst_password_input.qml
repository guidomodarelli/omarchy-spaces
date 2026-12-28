import QtQuick
import QtTest
import "../extras/fingerprint"

Item {
    width: 320
    height: 60

    PasswordInput {
        id: field
        anchors.fill: parent
        onCancel: clear()
    }
    SignalSpy { id: interrupt; target: field; signalName: "switchToPassword" }
    SignalSpy { id: submission; target: field; signalName: "submit" }
    SignalSpy { id: cancellation; target: field; signalName: "cancel" }

    TestCase {
        name: "PasswordInput"
        when: windowShown
        function init() {
            field.clear()
            field.pending = field.sent = field.requested = field.retry = false
            field.forceActiveFocus()
            interrupt.clear()
            submission.clear()
            cancellation.clear()
        }
        function test_fingerprintStillActiveWhileTyping() {
            keyClick(Qt.Key_A)
            compare(field.displayText, "•")
            compare(interrupt.count, 0)
            compare(submission.count, 0)
            keyClick(Qt.Key_Return)
            compare(interrupt.count, 1)
            compare(submission.count, 0)
            field.passwordRequested()
            compare(submission.count, 1)
            compare(field.length, 0)
            field.passwordRequested()
            verify(field.retry && !field.readOnly)
            compare(submission.count, 1)
        }
        function test_passwordAlreadyRequested() {
            field.passwordRequested()
            keyClick(Qt.Key_A)
            keyClick(Qt.Key_Return)
            compare(interrupt.count, 0)
            compare(submission.count, 1)
            compare(field.length, 0)
        }
        function test_cancel() {
            keyClick(Qt.Key_Return)
            keyClick(Qt.Key_A)
            keyClick(Qt.Key_Escape)
            compare(cancellation.count, 1)
            compare(field.length, 0)
            compare(interrupt.count, 0)
            compare(submission.count, 0)
        }
    }
}
