#define _GNU_SOURCE
#include <dlfcn.h>
#include <stdlib.h>
#include <string.h>
#include <wayland-client.h>

// Los programas que inicie Hyprland deben usar el cliente Wayland normal.
__attribute__((constructor)) static void isolate_preload(void) {
    unsetenv("LD_PRELOAD");
}

// Aquamarine pide xdg_wm_base v6 incluso cuando Sway solo anuncia v5.
// Limitar el bind del compositor anidado y dejar intactos sus clientes.
struct wl_proxy *wl_proxy_marshal_array_flags(struct wl_proxy *proxy, uint32_t opcode,
        const struct wl_interface *interface, uint32_t version, uint32_t flags,
        union wl_argument *arguments) {
    typeof(&wl_proxy_marshal_array_flags) marshal = dlsym(RTLD_NEXT, "wl_proxy_marshal_array_flags");
    if (interface && version == 6 && opcode == WL_REGISTRY_BIND &&
            strcmp(interface->name, "xdg_wm_base") == 0 &&
            strcmp(wl_proxy_get_class(proxy), "wl_registry") == 0) {
        version = 5;
        arguments[2].u = version;
    }
    return marshal(proxy, opcode, interface, version, flags, arguments);
}
