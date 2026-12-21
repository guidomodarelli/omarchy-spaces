import QtQuick

// Los dos efectos reciben el mismo formato de hypr/window-frame.lua.
// Los valores ausentes corresponden a una sesión sin Hyprbars.
QtObject {
  property var fields: []
  readonly property color activeBorder: fields[0] || "transparent"
  readonly property color inactiveBorder: fields[1] || "transparent"
  readonly property int borderSize: Number(fields[2]) || 0
  readonly property color titlebarColor: fields[3] || "transparent"
  readonly property int titlebarHeight: Number(fields[4]) || 0
  readonly property int rounding: Number(fields[5]) || 0
  readonly property color textColor: fields[6] || "white"
  readonly property string titlebarTag: fields[7] || "omarchy-titlebar"

  // Hyprland indica una etiqueta dinámica con un asterisco al final.
  function heightFor(details) {
    if (!titlebarHeight || !details?.floating || details.fullscreen === 2) return 0
    const tags = (details.tags ?? []).map(tag => tag.replace(/\*$/, ""))
    return tags.includes(titlebarTag) && !tags.includes("pip") ? titlebarHeight : 0
  }
}
