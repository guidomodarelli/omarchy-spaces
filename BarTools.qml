import QtQuick
import Quickshell.Hyprland
import qs.Ui
import qs.Commons as Commons

Grid {
  id: root
  required property var bar
  property bool showSearch: true
  columns: bar?.vertical ? 1 : 2
  spacing: Commons.Style.space(1)
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    bar: root.bar
    text: ""
    visible: root.showSearch
    tooltipText: strings.t("start.search")
    onPressed: Hyprland.dispatch('hl.dsp.event("spaces-menu apps")')
  }
  WidgetButton {
    bar: root.bar
    text: "󰖲"
    tooltipText: strings.t("start.overview") + "  ·  Super+Tab"
    onPressed: Hyprland.dispatch('hl.dsp.event("omarchy-spaces-switcher mission-control")')
  }
}
