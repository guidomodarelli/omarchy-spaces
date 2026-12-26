// El decorador de Omarchy consume el clic sobre el título antes que los
// atajos de Hyprland. Observar el movimiento real cubre también Super + ratón
// y las aplicaciones que dibujan su propia barra, sin interceptar la entrada.
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/config/ConfigValue.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/desktop/state/FocusState.hpp>
#include <hyprland/src/desktop/view/LayerSurface.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/ipc/s2/S2.hpp>
#include <hyprland/src/layout/LayoutManager.hpp>
#include <hyprland/src/managers/input/InputManager.hpp>
#include <hyprland/src/pointer/PointerManager.hpp>
#include <hyprland/src/protocols/core/Compositor.hpp>
#include <hyprland/src/protocols/core/Subcompositor.hpp>
#include <hyprland/protocols/wlr-layer-shell-unstable-v1.hpp>
#include <linux/input-event-codes.h>
#include <cmath>
#include <format>
#include <memory>
#include <string_view>
#include <stdexcept>

namespace {
// Con follow_mouse=0, al entrar en otra ventana sin hacer clic Hyprland
// puede dejar el puntero en la capa del separador. Devolver solo el puntero
// a la superficie bajo el ratón, sin cambiar el foco del teclado.
struct DividerPointer {
    CHyprSignalListener focus, keyboard, movement;
    CConfigValue<Config::INTEGER> followMouse{"input:follow_mouse"};

    // Un cliente Wayland puede tener varias ventanas, y cada ventana puede
    // repartir sus controles entre distintas superficies.
    static SP<CWLSurfaceResource> rootSurface(const WP<CWLSurfaceResource>& focus) {
        const auto surface = focus.lock();
        if (!surface) return nullptr;
        const auto role = Hyprutils::Memory::dynamicPointerCast<CSubsurfaceRole>(surface->m_role);
        if (!role) return surface;
        const auto child = role->m_subsurface.lock();
        return child ? child->t1Parent() : nullptr;
    }

    static bool sameWindow() {
        const auto& seat = g_pSeatManager->m_state;
        const auto pointer = rootSurface(seat.pointerFocus);
        return pointer && pointer == rootSurface(seat.keyboardFocus);
    }

    void update() {
        // Si hay espacio entre las ventanas, el puntero puede pasar por el
        // fondo (o por una zona sin superficie) antes de llegar al cliente.
        const auto resource = g_pSeatManager->m_state.pointerFocus.lock();
        if (!resource) return;
        const auto surface = Desktop::View::CWLSurface::fromResource(resource);
        const auto view = surface ? surface->view() : nullptr;
        const auto layer = view ? Desktop::View::CLayerSurface::fromView(view) : nullptr;
        if (layer && (layer->m_layer == ZWLR_LAYER_SHELL_V1_LAYER_BACKGROUND || layer->m_namespace == "omarchy-background")) return;
        // La ventana puede cambiar de superficie sin cambiar de tamaño,
        // por ejemplo al entrar en un control hijo con su propia rueda.
        if (view && !layer && view->type() != Desktop::View::VIEW_TYPE_LOCK_SCREEN && *followMouse == 0) return;
        movement.reset();
        if (!layer || layer->m_namespace != "omarchy-spaces-divider") return;

        const PHLLSREF divider = layer;
        movement = Event::bus()->m_events.input.mouse.move.listen([this, divider](const Vector2D& position, Event::SCallbackInfo& info) {
            if (!Desktop::View::validMapped(divider)) {
                movement.reset();
                return;
            }
            if (info.cancelled || *followMouse != 0 || g_pInputManager->hasHeldButtons()) return;
            g_pInputManager->refocusPointer();
            // Recuperar el comportamiento habitual dentro de la ventana
            // activa. El borde extendido todavía puede ser el de origen.
            const auto active = Desktop::focusState()->window();
            if (active && active->getWindowMainSurfaceBox().containsPoint(position) && sameWindow())
                movement.reset();
        });
    }

    DividerPointer() {
        focus = g_pSeatManager->m_events.pointerFocusChange.listen([this] { update(); });
        // Hacer clic puede cambiar el foco sin mover el puntero.
        keyboard = g_pSeatManager->m_events.keyboardFocusChange.listen([this] {
            if (movement && sameWindow()) movement.reset();
        });
        update();
    }
};

struct DragObserver {
    DividerPointer dividerPointer;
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
    return {"spaces-drag", "Previsualizar la ubicación de una ventana al moverla", "gmodarelli", "1.1.0"};
}

APICALL EXPORT void PLUGIN_EXIT() { observer.reset(); }
