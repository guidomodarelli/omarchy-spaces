// Compatibilidad con Hyprland 0.57, que aplica un radio a toda la superficie.
#include <hyprland/src/Compositor.hpp>
#include <hyprland/src/plugins/PluginAPI.hpp>
#include <hyprland/src/event/EventBus.hpp>
#include <hyprland/src/desktop/view/window/Window.hpp>
#include <hyprland/src/render/Context.hpp>
#include <hyprland/src/render/pass/SurfacePassElement.hpp>
#include <hyprland/src/output/Monitor.hpp>
#include <algorithm>
#include <stdexcept>

namespace {
CHyprSignalListener listener;

// Hyprland calcula la región opaca sin considerar clipBox. La franja no
// puede descartar píxeles del resto de la terminal ni del escritorio.
class TopStrip final : public CSurfacePassElement {
  public:
    using CSurfacePassElement::CSurfacePassElement;
    CRegion opaqueRegion(Render::CRenderContext&) override { return {}; }
};

void squareTop(const Event::SRenderStageEvent& event) {
    if (event.stage != RENDER_POST_WINDOW || !event.context || !event.monitor) return;
    auto& context = event.context->get();
    const auto window = context.m_data.currentWindow.lock();
    if (!window || !window->m_workspace || window->m_workspace->addressableName() != "special:qconsole") return;

    // Modificar solo el último dibujo de la ventana, nunca sus menús ni capturas
    // transformadas. Dos recortes disjuntos evitan mezclar dos veces el alfa.
    auto& pass = context.m_currentPass ? *context.m_currentPass : context.m_pass;
    auto& elements = pass.m_passElements;
    const auto found = std::find_if(elements.rbegin(), elements.rend(), [](const auto& item) {
        return item.element && item.element->type() == EK_SURFACE;
    });
    if (found == elements.rend()) return;
    auto* surface = dynamic_cast<CSurfacePassElement*>(found->element.get());
    if (!surface) return;
    auto& data = surface->m_data;
    if (data.pWindow != window || !data.mainSurface || data.popup || data.dontRound ||
        data.rounding < 1 || !data.clipBox.empty()) return;

    const auto box = surface->getTexBox().scale(event.monitor->m_scale).round();
    const int radius = data.rounding;
    if (box.h <= 2 * radius || box.w <= 2 * radius) return;
    auto top = data;
    top.dontRound = true;
    top.clipBox = CBox{box.x, box.y, box.w, static_cast<double>(radius)};
    data.clipBox = CBox{box.x, box.y + radius, box.w, box.h - radius};
    elements.insert(found.base(), {.element = makeUnique<TopStrip>(top)});
}
}

APICALL EXPORT std::string PLUGIN_API_VERSION() { return HYPRLAND_API_VERSION; }

APICALL EXPORT PLUGIN_DESCRIPTION_INFO PLUGIN_INIT(HANDLE) {
    if (std::string_view(__hyprland_api_get_hash()) != __hyprland_api_get_client_hash())
        throw std::runtime_error("Recompilá las esquinas de Quake para esta versión de Hyprland");
    listener = Event::bus()->m_events.render.stage.listen(squareTop);
    return {"spaces-quake", "Esquinas superiores rectas en Quake", "gmodarelli", "1.0.0"};
}

APICALL EXPORT void PLUGIN_EXIT() { listener.reset(); }
