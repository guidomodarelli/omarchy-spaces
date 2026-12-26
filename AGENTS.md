# Reglas de omarchy-spaces

## Todas las animaciones deben poder interrumpirse

- Un gesto, atajo, clic o arrastre válido toma el control de inmediato, incluso durante la entrada, el desplazamiento, el zoom o la salida de otra vista. Nunca exigir que termine una animación ni que el usuario repita la acción.
- Si continúa o invierte el mismo movimiento, partir de la posición visible y conservar la velocidad cuando corresponda. Si cambia de acción, retirar la transición anterior sin dejar una capa que tape la nueva o capture la entrada.
- Al interrumpir, detener los temporizadores y las animaciones anteriores e invalidar las respuestas asíncronas pendientes. Ningún callback viejo puede cerrar una vista reabierta, cambiar el foco o revertir una decisión posterior.
- Separar el efecto visual de la operación confirmada. Un cambio de escritorio, traslado, reordenamiento o eliminación ya confirmado se aplica una sola vez. Cancelar un gesto antes de confirmarlo no debe ejecutar esa operación.
- Probar la interrupción con acciones consecutivas antes de que termine la animación y volver a comprobar el estado una vez pasado el plazo original. Cubrir también el recorrido normal y las animaciones desactivadas.

## Pruebas de escritorio

Usá `bash extras/test-session/run.sh <comando>` para las pruebas ad hoc. Para Hyprland, dentro de esa sesión cargá `source tests/headless-parent.sh`, escribí la configuración en `$XDG_RUNTIME_DIR/hyprland.lua` y llamá a `start_compositor` como en `tests/glass-session.sh`. Priorizá headless y usá una ventana anidada solo si no arranca la pantalla virtual. Nunca envíes entradas de prueba a la sesión real.
