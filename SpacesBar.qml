pragma ComponentBehavior: Bound
import QtQuick
import qs.Ui

// Cada sección recibe su propia instancia. Los diseños con una sola
// conservan ambos accesos junto a Inicio hasta que se actualiza el perfil.
BarWidget {
  id: root
  moduleName: "gmodarelli.spaces"
  settings: null
  function close() { part.item?.close?.() }

  implicitWidth: part.implicitWidth
  implicitHeight: part.implicitHeight

  Loader {
    id: part
    anchors.fill: parent
    active: root.settings !== null
    sourceComponent: root.setting("spacesTools", false) ? tools : desktops
  }
  Component {
    id: desktops
    BarDesktops {
      bar: root.bar
      settings: root.settings
      popoutOwner: root
    }
  }
  Component {
    id: tools
    BarTools { bar: root.bar; popoutOwner: root }
  }
}
