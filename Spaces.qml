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

  Overview {
    id: overview
    onHandlesSwitchesChanged: if (handlesSwitches) slide.interrupt()
    omarchyPath: root.omarchyPath
    shell: root.shell
    manifest: root.manifest
  }

  Slide {
    id: slide
    onActiveChanged: if (active) overview.interruptForSlide()
  }
}
