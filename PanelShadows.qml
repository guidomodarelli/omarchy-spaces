pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Wayland
import qs.Commons as Commons
import qs.Ui

// Las superficies de la barra pertenecen a Omarchy. Adjuntar el efecto
// como hermano visual, sin alterar la máscara de entrada ni tomar el foco.
Item {
  id: service
  required property var observer
  readonly property var overlays: ["omarchy-menu", "omarchy-reminders", "omarchy-clipboard", "omarchy-emojis", "omarchy-osd"]

  onObserverChanged: observer?.inspectVisible()

  function decorate(container, panel, popup, keyboard, deck = null) {
    const surface = container.children.find(child => child instanceof BorderSurface)
    const host = deck ? panel.contentItem : container
    if (!surface || host.children.some(child => child instanceof PanelShadow && child.surface === surface)) return
    shadow.createObject(service, {surface, panel, popup, keyboard, deck})
  }

  Connections {
    target: service.observer
    function onSurfaceOpened(content) {
      const panel = content.QsWindow.window
      if (!panel) return
      const popup = panel instanceof PopupCard
      const keyboard = panel instanceof KeyboardPanel
      if (!popup && !keyboard) {
        if (!(panel instanceof PanelWindow)) return
        const layer = panel.WlrLayershell.namespace
        if (layer === "omarchy-notifications") {
          if (!service.children.some(child => child instanceof DeckObserver && child.panel === panel))
            notifications.createObject(service, {panel})
          return
        }
        if (!service.overlays.includes(layer)) return
      }
      for (const container of content.children) service.decorate(container, panel, popup, keyboard)
    }
  }

  // El servicio de avisos reutiliza una ventana por pantalla y agrega cada
  // aviso al contenedor que también usa como región de entrada.
  Component { id: notifications; DeckObserver {} }
  component DeckObserver: Item {
    id: watcher
    required property var panel
    readonly property var deck: panel?.mask?.item ?? null
    onPanelChanged: if (!panel) destroy()
    function refresh() {
      for (const toast of deck?.children ?? []) service.decorate(toast, panel, false, false, deck)
    }
    onDeckChanged: Qt.callLater(refresh)
    Connections {
      target: watcher.deck
      function onChildrenChanged() { Qt.callLater(watcher.refresh) }
    }
  }

  Component { id: shadow; PanelShadow {} }

  component PanelShadow: RectangularShadow {
    id: shade
    required property Item surface
    required property var panel
    required property bool popup
    required property bool keyboard
    required property Item deck
    // Los avisos se animan desde el centro superior dentro de un contenedor
    // recortado. Seguirlos desde fuera para conservar el degradado completo.
    readonly property Item toast: deck ? surface?.parent ?? null : null
    NotificationClose { toast: shade.toast }
    readonly property Item clipper: deck?.parent ?? null
    transformOrigin: Item.Top
    scale: toast?.scale ?? 1
    // El servicio conserva la propiedad para restaurar los Binding al
    // descargar Spaces. El padre visual sigue la superficie de Omarchy.
    Component.onCompleted: parent = Qt.binding(() => deck ? panel?.contentItem ?? null : surface?.parent ?? null)
    onSurfaceChanged: if (!surface) destroy()
    z: deck ? -1 : (surface?.z ?? 0) - 0.1
    x: (surface?.x ?? 0) + (toast?.x ?? 0) + (deck?.x ?? 0) + (clipper?.x ?? 0)
    y: (surface?.y ?? 0) + (toast?.y ?? 0) + (deck?.y ?? 0) + (clipper?.y ?? 0)
    width: surface?.width ?? 0
    height: surface?.height ?? 0
    radius: surface?.radius ?? 0
    visible: !!surface?.visible && width > 0 && height > 0
    opacity: (surface?.opacity ?? 0) * (toast?.opacity ?? 1)
    enabled: false
    // childAt() incluye hasta elementos deshabilitados. No interceptar
    // la lista que el filtro de rueda busca debajo de la sombra.
    containmentMask: QtObject { function contains(point: point): bool { return false } }
    blur: deck ? 14 : popup ? 10 : 36
    offset: Qt.vector2d(0, popup ? 1 : deck ? 3 : 7)
    color: "#99000000"

    // La ventana de la bandeja se ajusta al contenido. Reservar el margen
    // fuera del panel para no comprimir la lista ni recortar la sombra.
    readonly property int gutter: popup && panel
      ? Math.max(0, Math.min(8, Math.floor((panel.availableCardWidth - panel.contentWidth) / 2),
                            Math.floor((panel.availableCardHeight - panel.contentHeight) / 2))) : 0
    Binding { target: shade.popup ? shade.panel : null; property: "implicitWidth"; value: (shade.panel?.contentWidth ?? 0) + 2 * shade.gutter }
    Binding { target: shade.popup ? shade.panel : null; property: "implicitHeight"; value: (shade.panel?.contentHeight ?? 0) + 2 * shade.gutter }
    Binding { target: shade.popup ? shade.surface : null; property: "anchors.margins"; value: shade.gutter }

    readonly property bool network: keyboard && panel?.owner?.moduleName === "omarchy.network"
    function networkList(item) {
      if (!item) return null
      if (item instanceof ListView) return item
      for (const child of item.children) {
        const result = networkList(child)
        if (result) return result
      }
      return null
    }
    readonly property var networks: network ? networkList(panel.loadedContent) : null
    // La cabecera y las filas de DNS varían de alto. Dejar aire al pie
    // de la pantalla sin recortar la edición de credenciales.
    readonly property real listHeight: {
      if (!networks || !panel) return 0
      const preferred = Commons.Style.space(panel.owner.passwordSsid ? 252 : 180)
      const room = panel.availableCardHeight - panel.verticalContentInset - networks.y - Commons.Style.space(20)
      return Math.max(0, Math.min(networks.contentHeight, preferred, Math.max(Commons.Style.space(64), room)))
    }
    Binding {
      target: shade.networks
      property: "height"
      value: shade.listHeight
    }
  }
}
