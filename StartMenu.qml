pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as Controls
import "lib/applications.mjs" as Applications
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import qs.Ui
import qs.Commons as Commons

KeyboardPanel {
  id: menu
  required property bool family
  required property var strings
  required property var favorites
  property var spaces: null
  property int pendingWorkspace: 0
  readonly property bool superseded: !!bar?.sessionLocked || !!spaces?.overlayActive
  onSupersededChanged: if (open && superseded) close()
  property string page: "start"
  property string confirmation: ""
  property var recent: []
  readonly property string scripts: Quickshell.env("HOME") + "/.config/omarchy/plugins/gmodarelli.spaces/extras/desktop/"
  readonly property var commands: ({
    files: "omarchy-launch-files", settings: "omarchy-menu toggle setup",
    appearance: "omarchy-menu toggle appearance", advanced: "omarchy-menu toggle root",
    lock: "omarchy-system-lock", suspend: "systemctl suspend", monitor: "omarchy-launch-tui btop",
    logout: "omarchy-system logout", reboot: "omarchy-system reboot", shutdown: "omarchy-system shutdown",
    capture: "omarchy-menu toggle trigger.capture", clipboard: "omarchy-shell shell summon omarchy.clipboard",
    documents: 'xdg-open "$(xdg-user-dir DOCUMENTS)"', downloads: 'xdg-open "$(xdg-user-dir DOWNLOAD)"',
    pictures: 'xdg-open "$(xdg-user-dir PICTURES)"', keys: "omarchy-menu-keybindings"
  })
  function label(key) { return strings.t("start." + key) }
  // La confirmación de un desplazamiento anterior puede llegar cuando Inicio
  // ya está abierto en el destino. Solo el siguiente cambio debe cerrarlo.
  function workspaceChanged(id) {
    if (open && id !== pendingWorkspace) close()
    pendingWorkspace = 0
  }
  function show(target) {
    if (open && page === target && !confirmation) { close(); return }
    if (bar?.sessionLocked) return
    if (!open) pendingWorkspace = spaces?.prepareStartMenu() ?? 0
    confirmation = ""
    search.text = ""
    page = target
    open = true
    if (target === "start") {
      recent = []
      if (!history.running) history.running = true
    }
  }
  function choose(key) {
    if (["start", "session", "options", "apps"].includes(key)) {
      confirmation = ""
      page = key
      search.text = ""
      return
    }
    if (["logout","reboot","shutdown"].includes(key) && confirmation !== key) {
      confirmation = key
      return
    }
    close()
    if (key === "profile") Quickshell.execDetached(["python3", scripts + "switch_profile.py"])
    else if (key === "overview") Hyprland.dispatch('hl.dsp.event("omarchy-spaces-switcher mission-control")')
    else if (key === "snap") Hyprland.dispatch("function() omarchy_spaces_picker() end")
    else if (key === "desktop") Hyprland.dispatch("function() omarchy_spaces_show_desktop() end")
    else if (commands[key]) bar.run(commands[key])
  }
  function launch(entry) {
    if (!entry) return
    close()
    Quickshell.execDetached(["gtk-launch", entry.id])
  }
  property Process recentReader: Process {
    id: history
    command: ["python3", menu.scripts + "recent.py"]
    stdout: StdioCollector {
      onStreamFinished: if (menu.open && text.trim()) menu.recent = JSON.parse(text)
    }
  }
  readonly property bool listing: page === "apps" || search.text.trim() !== ""
  readonly property var apps: open && listing
    ? Applications.list(DesktopEntries.applications.values, search.text, key => menu.label(key)) : []
  readonly property var rows: confirmation ? [confirmation, "cancel"]
    : page === "session" ? ["lock","monitor","suspend","logout","reboot","shutdown","start"]
    : page === "options" ? ["settings","appearance","capture","clipboard","keys","profile","advanced","start"]
    : ["files","documents","downloads","pictures"]
  readonly property var icons: ({
    files:"", documents:"󰈙", downloads:"", pictures:"", options:"", session:"",
    overview:"󰖲", snap:"󰕰", desktop:"󰍹", lock:"", monitor:"󰄪", suspend:"", logout:"󰍃",
    reboot:"", shutdown:"", cancel:"", settings:"", appearance:"", capture:"",
    clipboard:"", keys:"", profile:"", advanced:"", start:""
  })
  focusTarget: search
  contentWidth: fittedContentWidth(Commons.Style.space(460))
  contentHeight: fittedContentHeight(listing ? Commons.Style.space(438) : body.implicitHeight + search.height + 12)
  Item {
    anchors.fill: parent
    TextInput {
      id: search
      // Ceder la capa si otra aplicación recibe el teclado. Cambiar el foco
      // entre controles del propio menú deja activa la misma ventana.
      Connections {
        target: search.Window.window
        function onActiveChanged() {
          if (menu.open && !target.active) menu.close()
        }
      }
      anchors { left: parent.left; right: parent.right; top: parent.top }
      height: 40
      clip: true
      color: Commons.Color.popups.text
      font.family: "sans-serif"
      font.pixelSize: 15
      verticalAlignment: TextInput.AlignVCenter
      leftPadding: 12
      selectByMouse: true
      maximumLength: 100
      Accessible.name: menu.label("search")
      Rectangle {
        anchors.fill: parent
        z: -1
        color: Commons.Style.hoverFill
        radius: 8
        Text {
          anchors { left: parent.left; leftMargin: 12; verticalCenter: parent.verticalCenter }
          visible: !search.text
          text: menu.confirmation ? menu.label("confirm").arg(menu.label(menu.confirmation))
              : menu.page === "session" || menu.page === "options" ? menu.label(menu.page) : "   " + menu.label("search")
          color: search.color
          font: search.font
        }
      }
      Keys.onEscapePressed: menu.close()
      Keys.onDownPressed: { results.keyboardNavigation = true; results.incrementCurrentIndex() }
      Keys.onUpPressed: { results.keyboardNavigation = true; results.decrementCurrentIndex() }
      onAccepted: if (menu.listing) menu.launch(menu.apps[Math.max(0, results.currentIndex)]?.entry)
      onTextChanged: { menu.confirmation = ""; results.currentIndex = 0 }
    }
    ListView {
      id: results
      property bool keyboardNavigation: false
      Controls.ScrollBar.vertical: Controls.ScrollBar { policy: Controls.ScrollBar.AsNeeded }
      anchors { top: search.bottom; topMargin: 10; bottom: back.top; left: parent.left; right: parent.right }
      visible: menu.listing
      clip: true
      model: menu.apps
      delegate: Column {
        id: result
        required property int index
        required property var modelData
        width: results.width
        StartSection {
          visible: !!result.modelData.heading
          text: result.modelData.heading
          // El divisor cambia la altura de la fila y con ella su posición.
          // El índice sigue estable cuando ListView reajusta el origen.
          divider: result.index > 0
        }
        StartAction {
          text: result.modelData.name
          iconSource: Quickshell.iconPath(result.modelData.entry.icon)
          highlighted: result.ListView.isCurrentItem && (results.keyboardNavigation || !pointer.hovered)
          onTriggered: menu.launch(result.modelData.entry)
        }
      }
      HoverHandler { id: pointer; onPointChanged: results.keyboardNavigation = false }
      Text {
        anchors.centerIn: parent
        visible: !results.count
        text: menu.label("empty")
        color: Commons.Color.popups.text
      }
    }
    StartAction {
      id: back
      anchors.bottom: parent.bottom
      visible: menu.listing
      text: "‹  " + menu.label("start")
      onTriggered: menu.choose("start")
    }
    Flickable {
      anchors { top: search.bottom; topMargin: 10; bottom: parent.bottom; left: parent.left; right: parent.right }
      visible: !menu.listing
      clip: true
      contentHeight: body.implicitHeight
      boundsBehavior: Flickable.StopAtBounds
      Column {
        id: body
        width: parent.width
        spacing: 0
        StartSection {
          visible: menu.page === "start"
          text: menu.label("applications")
          divider: false
          StartAction {
            anchors.right: parent.right
            width: 82
            compact: true
            text: menu.label("apps")
            submenu: true
            onTriggered: menu.choose("apps")
          }
        }
        Row {
          visible: menu.page === "start"
          width: parent.width
          Repeater {
            model: menu.favorites
            delegate: Rectangle {
              required property var modelData
              width: body.width / Math.max(1, menu.favorites.length)
              height: 74
              radius: 8
              color: favorite.containsMouse ? Commons.Style.hoverFill : "transparent"
              Image {
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 7 }
                width: 32; height: 32
                source: Quickshell.iconPath(parent.modelData.icon)
              }
              Text {
                anchors { bottom: parent.bottom; bottomMargin: 7 }
                width: parent.width
                elide: Text.ElideRight
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: menu.label(parent.modelData.id)
                font.family: "sans-serif"
                color: Commons.Color.popups.text
                font.pixelSize: 12
              }
              MouseArea {
                id: favorite
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: menu.launch(parent.modelData)
              }
            }
          }
        }
        StartSection { visible: menu.page === "start"; text: menu.label("folders") }
        Grid {
          width: parent.width
          columns: menu.page === "start" ? 2 : 1
          Repeater {
            model: menu.rows
            delegate: StartAction {
              required property string modelData
              glyph: menu.icons[modelData]
              width: body.width / parent.columns
              text: modelData === "profile" ? menu.label(menu.family ? "personal" : "family") : menu.label(modelData)
              submenu: ["options","session","advanced"].includes(modelData)
              onTriggered: {
                if (modelData === "cancel") menu.confirmation = ""
                else menu.choose(modelData)
              }
            }
          }
        }
        StartSection { visible: menu.page === "start"; text: menu.label("windows") }
        Row {
          visible: menu.page === "start"
          width: parent.width
          Repeater {
            model: ["overview","snap","desktop"]
            delegate: StartAction {
              required property string modelData
              glyph: menu.icons[modelData]
              width: body.width / 3
              text: menu.label(modelData)
              onTriggered: menu.choose(modelData)
            }
          }
        }
        StartSection { visible: menu.page === "start" && menu.recent.length > 0; text: menu.label("recent") }
        Repeater {
          model: menu.page === "start" ? menu.recent : []
          delegate: StartAction {
            required property var modelData
            compact: true
            glyph: ""
            text: modelData.name
            onTriggered: { menu.close(); Qt.openUrlExternally(modelData.url) }
          }
        }
        Rectangle {
          visible: menu.page === "start"
          width: body.width - 16
          x: 8
          height: 1
          color: Commons.Color.popups.text
          opacity: 0.16
        }
        Row {
          visible: menu.page === "start"
          topPadding: 6
          Repeater {
            model: ["options", "session"]
            delegate: StartAction {
              required property string modelData
              width: body.width / 2
              glyph: menu.icons[modelData]
              text: menu.label(modelData)
              submenu: true
              onTriggered: menu.choose(modelData)
            }
          }
        }
      }
    }
  }
}
