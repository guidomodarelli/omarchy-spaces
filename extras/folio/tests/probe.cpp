#include <QElapsedTimer>
#include <QGenericPlugin>
#include <QGuiApplication>
#include <QPointer>
#include <QQuickItem>
#include <QQuickWindow>
#include <QSignalSpy>
#include <QTest>
#include <QTimer>
#include <QWheelEvent>

// Este módulo se carga sólo en el binario de Folio que abre la prueba.
// Mide el indicador que se pinta en la ventana, con eventos de rueda reales de Qt.
class ScrollProbe final : public QGenericPlugin {
    Q_OBJECT
    Q_PLUGIN_METADATA(IID QGenericPluginFactoryInterface_iid FILE "probe.json")

    static QQuickItem *findBar(QQuickItem *item) {
        if (!item->isVisible() || !item->isEnabled()) return nullptr;
        if (item->inherits("QQuickScrollBar") && item->parentItem()->property("count").toInt() == 240)
            return item;
        for (auto *child : item->childItems())
            if (auto *found = findBar(child)) return found;
        return nullptr;
    }

    static int failure(int code, const char *reason) {
        qWarning() << "Folio" << qEnvironmentVariable("FOLIO_TEST_VIEW") << reason;
        return code;
    }

    static int exercise() {
        QPointer<QQuickWindow> window;
        QPointer<QQuickItem> bar;
        if (!QTest::qWaitFor([&] {
            for (auto *candidate : QGuiApplication::topLevelWindows()) {
                window = qobject_cast<QQuickWindow *>(candidate);
                if (window && window->isExposed() && (bar = findBar(window->contentItem()))) return true;
            }
            return false;
        })) return failure(2, "No se habilitó la vista con 240 archivos");
        if (window->property("viewMode").toString() != qEnvironmentVariable("FOLIO_TEST_VIEW")) return failure(3, "La vista activa no coincide con el caso");
        auto *view = bar->parentItem();
        auto *thumb = bar->property("contentItem").value<QQuickItem *>();
        if (!thumb) return failure(4, "No se encontró el indicador");
        const auto center = view->mapToScene({view->width()/2, view->height()/2});
        QTest::mouseMove(window, center.toPoint());
        QTest::qWait(80);
        QElapsedTimer clock;
        clock.start();
        const auto wheel = [&](int pixels) {
            QWheelEvent event(center, window->mapToGlobal(center), {0, pixels}, {0, -120},
                              Qt::NoButton, Qt::NoModifier, Qt::NoScrollPhase, false);
            event.setTimestamp(1000 + clock.elapsed());
            QGuiApplication::sendEvent(window, &event);
        };
        // Con Wayland la rueda también informa píxeles. En la otra ruta Folio
        // anima contentY por su cuenta sin activar el scroll nativo.
        for (int pixels : {-15, 0}) {
            if (thumb->isVisible()) return failure(5, "El indicador apareció antes de la rueda");
            QSignalSpy transitions(thumb, &QQuickItem::visibleChanged);
            const auto height = thumb->height();
            for (int i = 0; i < 4; ++i) {
                const auto before = thumb->y();
                wheel(pixels);
                QTest::qWait(355);
                if (thumb->y() <= before || !qFuzzyCompare(thumb->height(), height)) {
                    qWarning() << "Movimiento inesperado en el paso" << i << before << thumb->y()
                               << "alturas" << height << thumb->height();
                    return 6;
                }
                if (!thumb->isVisible() || thumb->opacity() <= 0 || transitions.size() != 1) {
                    qWarning() << "Barra interrumpida" << pixels << i << transitions.size();
                    return 7;
                }
            }
            if (!QTest::qWaitFor([&]{ return !thumb->isVisible(); }, 1200) || transitions.size() != 2)
                return failure(8, "El indicador no se ocultó una sola vez al finalizar");
        }
        return 0;
    }

public:
    QObject *create(const QString &, const QString &) override {
        QTimer::singleShot(0, this, []{ QCoreApplication::exit(exercise()); });
        return new QObject;
    }
};
#include "probe.moc"
