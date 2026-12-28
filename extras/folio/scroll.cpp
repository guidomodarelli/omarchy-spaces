#include <QCoreApplication>
#include <QGenericPlugin>
#include <QMetaProperty>
#include <QQuickItem>
#include <QTimer>
#include <QWheelEvent>

namespace {
constexpr int idleDelayMs = 550;
constexpr auto timerName = "folio-scroll-idle";

// Se conserva la visibilidad durante una ráfaga de rueda sin modificar
// la física, el tamaño, el arrastre ni la posición de la barra de Folio.
void holdBar(QQuickItem *bar, const QPoint &delta) {
    if (!QByteArrayView(bar->metaObject()->className()).startsWith("FolioScrollBar_")
        || bar->property("size").toReal() >= 1) return;
    const bool vertical = bar->property("orientation").toInt() == Qt::Vertical;
    if (!(vertical ? delta.y() : delta.x())) return;

    auto *timer = bar->findChild<QTimer *>(timerName, Qt::FindDirectChildrenOnly);
    if (timer && timer->isActive()) {
        timer->start();
        return;
    }
    const auto meta = bar->metaObject();
    const auto policy = meta->property(meta->indexOfProperty("policy"));
    const auto options = policy.enumerator();
    if (!options.isValid()) return;
    const int automatic = options.keyToValue("AsNeeded");
    const int visible = options.keyToValue("AlwaysOn");
    if (automatic < 0 || visible < 0 || policy.read(bar).toInt() != automatic) return;
    if (!policy.write(bar, visible)) return;
    if (!timer) {
        timer = new QTimer(bar);
        timer->setObjectName(timerName);
        timer->setSingleShot(true);
        QObject::connect(timer, &QTimer::timeout, bar, [bar, policy, automatic, visible] {
            if (policy.read(bar).toInt() == visible) policy.write(bar, automatic);
        });
    }
    timer->start(idleDelayMs);
}
}

class FolioScroll final : public QGenericPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "plugin.json")

    bool eventFilter(QObject *receiver, QEvent *event) override {
        if (event->type() != QEvent::Wheel || !receiver->inherits("QQuickFlickable")) return false;
        auto *wheel = static_cast<QWheelEvent *>(event);
        if (wheel->phase() != Qt::NoScrollPhase || wheel->modifiers().testFlag(Qt::ControlModifier)) return false;
        const QPoint delta = wheel->pixelDelta().isNull() ? wheel->angleDelta() : wheel->pixelDelta();
        for (auto *child : static_cast<QQuickItem *>(receiver)->childItems()) {
            if (child->inherits("QQuickScrollBar")) holdBar(child, delta);
        }
        return false;
    }

public:
    QObject *create(const QString &, const QString &) override {
        QCoreApplication::instance()->installEventFilter(this);
        return new QObject;
    }
};
#include "scroll.moc"
