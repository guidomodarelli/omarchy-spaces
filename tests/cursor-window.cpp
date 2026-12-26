#include <QGuiApplication>
#include <QPainter>
#include <QRasterWindow>
#include <QTimer>
#include <memory>
#include <vector>

// Una ventana hija de Qt crea una subsuperficie Wayland con su propio
// destino de entrada. Una ventana de una sola superficie no cubre ese caso.
class TestWindow : public QRasterWindow {
  public:
    explicit TestWindow(QWindow* parent = nullptr) : QRasterWindow(parent) {}
    void paintEvent(QPaintEvent*) override {
        QPainter painter(this);
        painter.fillRect(QRect(QPoint(), size()), parent() ? Qt::darkGreen : Qt::lightGray);
    }
};

int main(int argc, char** argv) {
    QGuiApplication application(argc, argv);
    std::vector<std::unique_ptr<TestWindow>> windows;
    for (int i = 1; i < argc; ++i) {
        auto& window = windows.emplace_back(std::make_unique<TestWindow>());
        window->setTitle(argv[i]);
        window->resize(480, 400);
        auto child = new TestWindow(window.get());
        child->setGeometry(20, 20, 135, 80);
        child->show();
        window->show();
    }
    QTimer::singleShot(30000, &application, &QGuiApplication::quit);
    return application.exec();
}
