// El decorador de Omarchy consume el clic sobre el título antes que los
// atajos de Hyprland. Observar el movimiento real cubre también Super + ratón
// y las aplicaciones que dibujan su propia barra, sin interceptar la entrada.
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/pointer/PointerManager.hpp>
#include <linux/input-event-codes.h>
#include <cmath>
#include <format>
#include <memory>
#include <string_view>
#include <stdexcept>

namespace {
struct DragObserver {
    CHyprSignalListener motion, frame, ended, keyboard, opened, closed, click;
    bool pressed = false;
    uintptr_t address = 0;
    // Un redimensionado con el ratón solo se anuncia al empezar y al soltar:
    // Spaces espera a la forma final antes de decidir si el grupo la adopta.
    uintptr_t resizing = 0;
    bool pending = false;
    bool cancelled = false;

    void send(std::string_view action) {
        const auto point = Pointer::mgr()->untransformedPosition();
        IPC::Socket2::sock()->postEvent({"omarchy-spaces-drag",
            std::format("{} {:x} {} {}", action, address, std::floor(point.x), std::floor(point.y))});
        pending = false;
    }

    // Escuchar clics solo mientras existe el selector. El clic de la barra de
    // título puede iniciar un movimiento y en ese caso la liberación es drop.
    void watchClicks() {
        pressed = false;
        click = Event::bus()->m_events.input.mouse.button.listen([this](const IPointer::SButtonEvent& event, Event::SCallbackInfo&) {
            if (event.button != BTN_LEFT) return;
            if (event.state == WL_POINTER_BUTTON_STATE_PRESSED) pressed = true;
            else if (pressed) {
                pressed = false;
                if (!address) send("click");
            }
        });
        // La existencia del archivo no garantiza que Hyprland lo haya cargado.
        // La capa deja pasar los arrastres solo cuando ya escucha el botón.
        IPC::Socket2::sock()->postEvent({"omarchy-spaces-drag", "watch"});
    }

    DragObserver() {
        opened = Event::bus()->m_events.layer.opened.listen([this](PHLLS layer) {
            if (layer && layer->m_namespace == "omarchy-spaces-snap") watchClicks();
        });
        closed = Event::bus()->m_events.layer.closed.listen([this](PHLLS layer) {
            if (layer && layer->m_namespace == "omarchy-spaces-snap") click.reset();
        });
        const auto& drag = g_layoutManager->dragController();
        motion = drag->m_events.motion.listen([this] {
            const auto& controller = g_layoutManager->dragController();
            const auto target = controller->target();
            const auto window = target ? target->window() : nullptr;
            if (controller->mode() == MBIND_RESIZE && window && !resizing) {
                resizing = reinterpret_cast<uintptr_t>(window.get());
                IPC::Socket2::sock()->postEvent({"omarchy-spaces-drag", std::format("resize {:x} 0 0", resizing)});
            }
            if (controller->mode() != MBIND_MOVE) return;
            if (!window || !window->mapped() || window->isHidden() || (window->m_state & Desktop::View::WINDOW_STATE_PINNED)) return;
            pressed = false;
            address = reinterpret_cast<uintptr_t>(window.get());
            pending = true;
        });
        // Como máximo un aviso por cuadro. Al soltar se toman las coordenadas
        // finales aunque el último movimiento no haya llegado a dibujarse.
        frame = Event::bus()->m_events.render.pre.listen([this](PHLMONITOR) {
            if (pending && !cancelled) send("move");
        });
        keyboard = Event::bus()->m_events.input.keyboard.key.listen([this](const IKeyboard::SKeyEvent& key, Event::SCallbackInfo&) {
            if (address && key.keycode == KEY_ESC && key.state == WL_KEYBOARD_KEY_STATE_PRESSED) {
                cancelled = true;
                send("cancel");
            }
        });
        ended = drag->m_events.ended.listen([this] {
            if (resizing) IPC::Socket2::sock()->postEvent({"omarchy-spaces-drag", std::format("resized {:x} 0 0", resizing)});
            resizing = 0;
            if (address && !cancelled) send("drop");
            address = 0;
            pending = cancelled = false;
        });
    }
};
std::unique_ptr<DragObserver> observer;
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Spaces necesita recompilar el observador para esta versión de Hyprland");
    observer = std::make_unique<DragObserver>();
    return {"spaces-drag", "Previsualizar la ubicación de una ventana al moverla", "gmodarelli", "1.0.0"};
}

APICALL EXPORT void PLUGIN_EXIT() { observer.reset(); }
