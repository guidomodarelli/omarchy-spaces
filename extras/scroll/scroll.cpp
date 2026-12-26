#include "scroll-curve.h"

#include <QElapsedTimer>
#include <QGuiApplication>
#include <QPointer>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlExtensionPlugin>
#include <QQuickItem>
#include <QQuickWindow>
#include <QScopedValueRollback>
#include <QTimer>
#include <QWheelEvent>

namespace {

// Solo listas y grillas. Un Flickable genérico puede representar un calendario,
// una vista con zoom o un panel de controles. Admitirlo solo en menús conocidos.
bool isList(QQuickItem *item) {
    if (item->inherits("QQuickListView") || item->inherits("QQuickGridView")) return true;
    const auto *context = QQmlEngine::contextForObject(item);
    if (!context) return false;
    const auto path = context->baseUrl().path();
    return path.endsWith("/StartMenu.qml") || path.endsWith("/WindowMenu.qml")
        || path.endsWith("/clipboard/Clipboard.qml");
}

QQuickItem *scrollTarget(QQuickWindow *window, QPointF position) {
    QQuickItem *target = nullptr;
    for (auto *item = window->contentItem(); item;) {
        if (!item->isEnabled() || item->inherits("QQuickScrollBar") || item->inherits("QQuickSlider")
            || item->inherits("QQuickSpinBox") || item->inherits("QQuickComboBox")
            || item->inherits("QQuickTextInput") || item->inherits("QQuickTextEdit")) return nullptr;
        if (item->inherits("QQuickFlickable")) {
            if (!isList(item) || !item->property("interactive").toBool()
                || item->property("contentHeight").toReal() <= item->height()) return nullptr;
            target = item;
        }
        const auto local = item->mapFromScene(position);
        item = item->childAt(local.x(), local.y());
    }
    return target;
}

// Solo observa la apertura de ventanas de este proceso. No lee el contenido
// de las aplicaciones ni interviene en el envío de entrada de Qt.
class PanelObserver : public QObject {
    Q_OBJECT
public:
    PanelObserver() {
        qGuiApp->installEventFilter(this);
    }

    Q_INVOKABLE void inspectVisible() {
        for (auto *window : QGuiApplication::topLevelWindows()) {
            if (window->isVisible()) inspect(window);
        }
    }

signals:
    void surfaceOpened(QQuickItem *content);

private:
    void inspect(QWindow *window) {
        if (auto *quick = qobject_cast<QQuickWindow *>(window)) {
            // Quickshell puede cerrar o sustituir el panel durante la apertura.
            QTimer::singleShot(0, this, [this, surface = QPointer<QQuickWindow>(quick)] {
                if (surface && surface->isVisible()) emit surfaceOpened(surface->contentItem());
            });
        }
    }

    bool eventFilter(QObject *receiver, QEvent *event) override {
        if (event->type() == QEvent::Show) inspect(qobject_cast<QWindow *>(receiver));
        return false;
    }
};

class ScrollAcceleration : public QObject {
    Q_OBJECT
    Q_PROPERTY(QObject *panels READ panels CONSTANT)
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
public:
    ScrollAcceleration() {
        clock.start();
        connect(qGuiApp, &QGuiApplication::focusWindowChanged, this, &ScrollAcceleration::watch);
    }

    QObject *panels() { return &observer; }
    bool enabled() const { return listening; }
    void setEnabled(bool enabled) {
        if (listening == enabled) return;
        listening = enabled;
        watch(qGuiApp->focusWindow());
        emit enabledChanged();
    }

signals:
    void enabledChanged();

private:
    // El filtro vive con el servicio de Spaces y solo en la ventana de
    // Quickshell que tiene foco. El resto de las aplicaciones queda fuera.
    void watch(QWindow *next) {
        if (window) window->removeEventFilter(this);
        target.clear();
        window = listening ? qobject_cast<QQuickWindow *>(next) : nullptr;
        if (window) window->installEventFilter(this);
    }

    bool eventFilter(QObject *receiver, QEvent *event) override {
        static thread_local bool forwarding = false;
        if (event->type() != QEvent::Wheel || forwarding || receiver != window) return false;
        const auto *wheel = static_cast<QWheelEvent *>(event);
        const auto pixels = wheel->pixelDelta();
        const auto angles = wheel->angleDelta();
        if (wheel->modifiers() != Qt::NoModifier || wheel->buttons() != Qt::NoButton
            || wheel->phase() == Qt::ScrollEnd || wheel->phase() == Qt::ScrollMomentum
            || std::abs(pixels.x()) > std::abs(pixels.y()) || std::abs(angles.x()) > std::abs(angles.y())
            || (!pixels.y() && !angles.y())) {
            target.clear();
            return false;
        }
        auto *list = scrollTarget(window, wheel->position());
        if (!list || list != target || wheel->phase() == Qt::ScrollBegin || device != wheel->pointingDevice()) {
            curve = {};
            target = list;
            device = wheel->pointingDevice();
        }
        if (!list) return false;

        // Un paso convencional equivale a 120 octavos de grado. Wayland
        // puede entregar ambos deltas incluso para una rueda con muescas.
        const double distance = pixels.y() ? pixels.y() : angles.y() / 8.0;
        const double gain = curve.factor(distance, clock.elapsed());
        if (gain <= 1) return false;

        // Dejar a Qt y a los WheelHandler de Omarchy sus límites, dirección
        // natural y animaciones. Reemplazar solo el desplazamiento vertical.
        auto scaled = [gain](QPoint delta) { return QPoint(delta.x(), qRound(delta.y() * gain)); };
        QWheelEvent accelerated(wheel->position(), wheel->globalPosition(), scaled(pixels), scaled(angles),
                                wheel->buttons(), wheel->modifiers(), wheel->phase(), wheel->inverted(),
                                wheel->source(), wheel->pointingDevice());
        accelerated.setTimestamp(wheel->timestamp());
        QScopedValueRollback guard(forwarding, true);
        QCoreApplication::sendEvent(receiver, &accelerated);
        event->setAccepted(accelerated.isAccepted());
        return true;
    }

    PanelObserver observer;
    QPointer<QQuickWindow> window;
    QPointer<QQuickItem> target;
    const QPointingDevice *device = nullptr;
    QElapsedTimer clock;
    ScrollCurve curve;
    bool listening = false;
};

} // namespace

class SpacesScrollPlugin final : public QQmlExtensionPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QQmlExtensionInterface_iid)
public:
    void registerTypes(const char *uri) override {
        qmlRegisterType<ScrollAcceleration>(uri, 1, 0, "ScrollAcceleration");
    }
};

#include "scroll.moc"
