import QtQuick

// gmodarelli.spaces: macOS-style desktops for Omarchy. A service that stays
// loaded inside omarchy-shell, so Hyprland's events (sent by hypr/*.lua) reach
// it without starting a process.
// - Overview.qml: Mission Control (windows of the desktop and the desktops bar).
// - Slide.qml: the desktop switch that slides like on a Mac.
Item {
  id: root

  // Injected by omarchy-shell when the plugin loads.
  property string omarchyPath: ""
  property var shell: null
  property var manifest: null

  SnapSession {
    id: snap
    suspendDividers: overview.opened || slide.active
    onActiveChanged: if (active) {
      slide.interrupt()
      overview.interruptForSnap()
    }
    onFocusRequested: address => overview.focusSelection(address)
    onGroupActivated: members => overview.finishGroup(members)
  }

  Overview {
    id: overview
    snapSession: snap
    onHandlesSwitchesChanged: if (handlesSwitches) {
      snap.cancel()
      slide.interrupt()
    }
    omarchyPath: root.omarchyPath
    shell: root.shell
    manifest: root.manifest
  }

  Slide {
    id: slide
    onActiveChanged: if (active) {
      snap.cancel()
      overview.interruptForSlide()
    }
  }
}
