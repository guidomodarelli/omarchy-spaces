# Spaces

macOS-style desktops for [Omarchy](https://omarchy.org/), as an Omarchy shell plugin (`gmodarelli.spaces`).

- **Sliding desktop switch.** The whole desktop (wallpaper and windows) slides out and the next one slides in from the side, with a dark gap between them, like on a Mac. Super + number, Super + Ctrl + Tab and Ctrl + Super + Left/Right all slide; pressing again while it slides keeps the same strip going to the new destination. Three fingers sideways drag the desktop under your fingers and commit past halfway or on a flick. Hyprland switches as soon as the destination is decided, under the sliding strip, so the bar follows each destination instead of waiting for the slide to end.
- **Only existing desktops.** Like on a Mac, no shortcut, arrow or swipe takes you to a desktop that has not been created: Super + 0 with five desktops, Ctrl + Super + Right on the last one or a swipe past it do nothing, and the arrows and swipes skip a gap. Moving a window (Super + Shift + number) to a desktop that does not exist does nothing either. New desktops are added with **+** in Mission Control.
- **Mission Control.** Ctrl + Super + Up, or three fingers up, spreads the windows of the current desktop from where they are on screen, like on a Mac: each one keeps its arrangement (left, right, above, below), only those that overlap move, as little as possible, and a pile of windows on top of each other spreads in a small grid. Three fingers down closes it following the fingers. Super + Tab or Super + Shift + Tab opens the same grid from the keyboard, and it stays open to pick a window with the mouse, the arrows, Tab and Enter (Escape or Super + Tab again closes it). Hovering a window in the grid shows an x on its top left corner that closes it without leaving the view.
- **Alt + acento grave (\`).** Mantené Alt y tocá el acento grave para recorrer las ventanas del escritorio. Sumá **Shift** para retroceder, incluso a mitad del recorrido. El escritorio se reduce al 94 % en 250 ms. Las demás ventanas se ven atenuadas en su lugar. Un halo difuminado marca la selección y un fundido de 155 ms acompaña cada cambio. Soltá Alt o hacé clic para traer al frente solo la que elegiste. Podés escribir de inmediato mientras el escritorio vuelve a su tamaño en 180 ms. Las demás ventanas conservan su orden. Para cancelar, apretá Esc antes de soltar Alt. El botón rojo cierra la ventana marcada.
- **Ventana con foco.** En el escritorio normal, el mismo color de acento y un halo indican cuál tiene el foco. Las ventanas flotantes y en mosaico se muestran con un borde de 1 px. El halo activo usa el 9 % de opacidad por defecto.
- **Alt + Tab like on Windows.** With no animation, the windows of the current desktop in order of use: Alt + Tab once goes to the last window used and again comes back; holding Alt, each Tab goes one window further back and Shift + Tab one forward. Alt + Shift + Tab alone goes to the window used longest ago.
- **Mac window titlebars.** On floating desktops, Omarchy's titlebars get the Mac's red, yellow and green round buttons on the left (close, minimize, maximize), with their symbol on hover and the icon and title beside the green button; the tile button goes away (Super + T still tiles unless floating_only is enabled). Window corners are rounder, like on a Mac, unless Omarchy's corners setting picks sharp or rounded. The sliding desktop switch draws the titlebars too, so they do not vanish while it slides.
- **Desktops bar.** At the top of Mission Control. It grows into live thumbnails when the pointer reaches the top edge, on a second swipe up, while dragging a window, or when opened with Ctrl + Super + Up.
  - Click a desktop to go there: it grows from its thumbnail until it fills the screen, like on a Mac.
  - Drag a window onto a desktop to move it there; the other cards close the gap while you drag.
  - **+** adds a desktop, which slides in from the right; **x** removes one: it sinks into the screen and the others slide over its place (its windows move to its neighbour).
  - Up to 16 desktops with a single monitor. The thumbnails shrink as desktops are added, so all of them always fit.
  - Drag a desktop to reorder it; double-click its name to rename it.
- **Desktops in the Omarchy bar.** A bar widget (`gmodarelli.spaces`) in place of Omarchy's Workspaces: the same look, numbered 1-16 in a single row.
- **Switching with Mission Control open.** The keyboard shortcuts and the sideways swipe change desktop without closing it: the windows of the old desktop slide out and the new ones slide in.

It assumes Omarchy's per-monitor workspaces and Hyprland's Lua configuration. Omarchy gives every monitor ten workspace numbers (1-10, 11-20, ...); with a single monitor Spaces lets it use the next six too, so it can have 16 desktops. With several monitors each keeps ten, since the next numbers belong to the next monitor; plugging one in later moves desktops 11-16 onto it.

## Demo

One video per case (the author's own desktops are blurred).

<details>
<summary>Keyboard switch: Ctrl + Super + Left/Right, Super + number and Super + Ctrl + Tab</summary>

https://github.com/user-attachments/assets/c3d5fbf7-0674-4e9d-bbb4-da89a0c09120

</details>

<details>
<summary>Pressing again while it slides keeps the same strip going to the new destination</summary>

https://github.com/user-attachments/assets/74a9fc98-b4dd-468c-880c-fe577d2bc5e3

</details>

<details>
<summary>Three fingers sideways: follows the fingers, commits past halfway, springs back when released before</summary>

https://github.com/user-attachments/assets/2f881b94-3f0e-40d0-8631-722105a46ecb

</details>

<details>
<summary>Mission Control: Ctrl + Super + Up spreads the windows into cards</summary>

https://github.com/user-attachments/assets/884a2d01-5f63-4194-b356-497254ce0b95

</details>

<details>
<summary>Click a desktop in the bar to go there</summary>

https://github.com/user-attachments/assets/0db07063-361a-4510-8640-dd56f7d6a945

</details>

<details>
<summary>Drag a window onto another desktop; the other cards close the gap</summary>

https://github.com/user-attachments/assets/b0899de3-25ba-4a9a-8647-f7fba0e044d0

</details>

<details>
<summary>Switching desktop with Mission Control open keeps it open and slides the cards</summary>

https://github.com/user-attachments/assets/52ec7680-b44c-4892-b8d9-e7bec6eba865

</details>

<details>
<summary>Remove a desktop (its windows move to its neighbour) and add one with +</summary>

https://github.com/user-attachments/assets/db535e1a-9d57-44cf-9b1a-b4cc273aec26

</details>

<details>
<summary>Drag a desktop to reorder it, double-click its name to rename it</summary>

https://github.com/user-attachments/assets/90a2365f-31bc-4b25-8929-4ffb95ba4da5

</details>

<details>
<summary>Picking a desktop in Mission Control zooms it from its thumbnail to the full screen</summary>

https://github.com/user-attachments/assets/87c11a03-a13c-483e-aa43-3071aa9c5122

</details>

<details>
<summary>Adding a desktop slides it in from the right</summary>

https://github.com/user-attachments/assets/c0109826-2f5b-4d21-8761-d985f07df1a3

</details>

<details>
<summary>Removing a desktop sinks it into the screen and the others slide into its place</summary>

https://github.com/user-attachments/assets/63f9a3e5-1dbc-404a-8577-e672c1132632

</details>

<details>
<summary>Up to 16 desktops: the bar shrinks the thumbnails so all of them fit</summary>

https://github.com/user-attachments/assets/49d751af-adc9-4c41-ac42-ede287d46ea8

</details>

<details>
<summary>The Omarchy bar (enlarged below) highlights each desktop the slide passes, not only the last one</summary>

https://github.com/user-attachments/assets/60d704e6-43f2-4dfc-8d04-efe63328321a

</details>

## Install

```bash
omarchy plugin add https://github.com/guidomodarelli/omarchy-spaces.git --enable --yes
```

Then run its installer and reload Hyprland:

```bash
bash ~/.config/omarchy/plugins/gmodarelli.spaces/extras/desktop/install.sh
hyprctl reload
```

It builds the native components, puts the desktops widget in the bar instead of Omarchy's, loads the Hyprland side from `~/.config/hypr/bindings.lua` and turns on the desktop layout. You can run it again after updating Hyprland or Spaces. With `--defer-layout` it skips the layout, so another widget can be placed before running `extras/desktop/setup_desktop.py`.

It replaces these Omarchy defaults:

| Keys / gesture | Omarchy default | With Spaces |
|---|---|---|
| Super + Tab, Super + Shift + Tab | Next / previous desktop | Mission Control grid; Ctrl + Super + Left/Right switch desktops |
| Alt + Tab, Alt + Shift + Tab | Next / previous window in layout order | Next / previous window in order of use, like on Windows |
| Ctrl + Super + Left/Right | Grouped window focus | Previous / next desktop; grouped window focus moves to Ctrl + Super + Alt + Left/Right |
| Three fingers up | Quake console | Mission Control (the console stays on Super + `) |
| Three fingers down | Omarchy menu | Closes Mission Control when open; otherwise still the menu |

### Personalizar las ventanas

Desde la versión 0.14, los dos perfiles usan ventanas flotantes con borde de 1 px y halo al 9 %. Los colores siguen el tema activo. Estos valores están en `hypr/window-options.lua` y se aplican con el cargador habitual de Spaces.

Si querés otros valores, podés sobrescribirlos antes del `dofile` de Spaces en `~/.config/hypr/bindings.lua` y ejecutar `hyprctl reload`. Este ejemplo vuelve a habilitar los otros diseños.

```lua
omarchy_spaces_options = {
  border_size = 1,
  halo_opacity = 9,
  floating_only = false,
}
```

- `border_size` controla el borde de la ventana flotante activa entre 0 y 20 px. El valor inicial es 1 px. Los valores 0 y 1 también ajustan el borde general.
- `halo_opacity` admite enteros de 0 a 100 y empieza en 9. Usá 0 para apagar el halo.
- `floating_only` está activado en los dos perfiles. Al activarlo, Spaces ignora los diseños guardados de Omarchy y evita que un clic en el escritorio actual cambie su modo. Desactiva el cambio de diseño con Super + L y desactiva Super + Alt + L, XF86Display, Super + T, Super + J y Super + Ctrl + F. Super + O fija o desfija sin cambiar de modo. Conserva Super + Z, Super + F y Super + Alt + F. El menú y el dock de Omarchy pueden seguir mostrando opciones de diseño. Al volver a `false` se aplican los diseños que tenga guardados Omarchy.

### Menú de distribución y desplazamiento

Para ocultar también los diseños en el menú de Apariencia, Spaces incluye [la extensión del menú](extras/desktop/omarchy-menu.jsonc). Si no tenés otras entradas propias, podés usarla como destino del enlace `~/.config/omarchy/extensions/omarchy-menu.jsonc`. Si personalizaste ese archivo, incorporá solo las tres entradas y conservá las tuyas. Esta extensión es opcional e independiente del bloqueo de cambios de modo. Retirala si volvés a permitir otros diseños.

En las listas y grillas con foco de la interfaz de Omarchy, los pasos rápidos de rueda y los gestos rápidos del touchpad aumentan el recorrido de forma gradual hasta 2,2 veces. El primer paso, los movimientos suaves, las pausas y los cambios de sentido o de lista recuperan la precisión normal. Se conservan los modificadores, el arrastre de la barra, el puntero y las otras aplicaciones.

El servicio prepara el módulo de Qt en segundo plano al cargar Spaces. Usa `gcc`, `pkgconf`, `qt6-base` y `qt6-declarative`. Solo recompila cuando cambian las fuentes o Qt. Los archivos de `$XDG_CACHE_HOME/omarchy-spaces/scroll` (por defecto `~/.cache/omarchy-spaces/scroll`) son descartables. Sin compilador o ante un fallo, se conserva el desplazamiento normal. Con la sesión bloqueada queda inactivo.

### Optional: touchpad helper

libinput sometimes reads a fast three-finger sideways swipe as a pinch, and Hyprland never sees it as a swipe. The helper in `extras/touchpad-pinch/` reads those from the touchpad and forwards them, so no swipe is lost. Hyprland starts it on its own; it needs read access to the touchpad, granted by a udev rule that applies only to touchpads and only for the active session:

```bash
~/.config/omarchy/plugins/gmodarelli.spaces/extras/touchpad-pinch/install.sh
hyprctl reload
```

## State

Added desktops and their names are kept in `${XDG_STATE_HOME:-~/.local/state}/omarchy-spaces/`.

## Development

```bash
tests/run.sh
omarchy plugin validate .
```

Las pruebas automáticas crean un directorio personal y un bus D-Bus privados sin activación de portales. Para otras pruebas de agentes usá `bash extras/test-session/run.sh <comando>`. En una sesión con systemd de usuario, el lanzador agrupa los procesos en una unidad `spaces-test-<uuid>.scope`. El instalador de escritorio enlaza un filtro para que Omarchy omita solo los avisos de caída de esas unidades. Los fallos quedan en el journal y se conservan las alertas de memoria. El filtro entra en vigor al iniciar sesión o al ejecutar `systemctl --user daemon-reload` y `systemctl --user try-restart omarchy-crash-watch`. Para desactivarlo, reemplazá el enlace `~/.config/systemd/user/omarchy-crash-watch.service.d/50-spaces.conf` por un enlace a `/dev/null` y repetí esos comandos.

`bash tests/animation-timing.sh` mide cuánto tarda en dibujarse cada cuadro de las animaciones con 40 ventanas y 8 escritorios. Falla si la mitad de los cuadros de alguna lleva 4 ms o más.

`bash tests/overview-backdrop.sh` mide en un Hyprland privado que la ventana real no se vea detrás de la que se achica al abrir o cerrar la vista con el dedo, restaurar un grupo o deslizar entre escritorios.

`bash tests/glass-session.sh` y `bash tests/titlebars.sh` arrancan Hyprland en Sway headless con GLES2. Si la pantalla virtual no arranca, abren una ventana anidada en el escritorio disponible. Los errores de las comprobaciones no activan ese respaldo. Las pruebas que siguen usan `tests/desktop-session.sh`: preparan solas un Hyprland privado con los atajos de Omarchy, Spaces, un teclado, un puntero y las ventanas que necesitan, sin tocar tu escritorio. Con `ANIMATIONS=false` corren sin animaciones y con `SPACES_TRACE=1` muestran cada paso.

`bash tests/overview-preview.sh` comprueba el orden de las ventanas, la confirmación, la cancelación y las interrupciones durante el zoom y el fundido.

`bash tests/overview-reorder.sh` comprueba que las tarjetas quedan quietas al reordenar el escritorio que se está viendo y que una ventana nueva aparece en su lugar.

Consultá el estado con `omarchy-shell gmodarelli.spaces status` y `omarchy-shell gmodarelli.spaces.slide status`. Si después de recargar los plugins sigue apareciendo la versión anterior, ejecutá `omarchy restart shell`. Para cambios en los atajos, ejecutá también `hyprctl reload`.

## License

MIT

### Títulos de ventanas en Omarchy

Con `omarchy-hyprland-titlebars` 0.7.4, ejecutá `bash extras/titlebars/build.sh` desde el plugin para mostrar el título dinámico. Se compila en la caché del usuario y se conserva el nombre de la aplicación para ventanas sin título. Después de actualizar Hyprland, volvé a ejecutar el comando. Sin una compilación compatible se usa la barra original de Omarchy, que prefiere el nombre de la aplicación.

### Ventanas flotantes

- Super + Alt + F maximiza la ventana sin contorno ni márgenes. Conserva la barra del sistema y los tres botones del título. La ventana se ajusta si la barra cambia de altura o se recarga. Pulsá el mismo atajo para restaurarla.
- Super + flechas acomoda la ventana en mitades o esquinas.
- Super + Z abre el selector de distribuciones para la ventana activa.
- Super + Alt + C centra la ventana con el tamaño de apertura del escritorio flotante de Omarchy. Volvé a apretar el atajo para restaurar la posición y el tamaño anteriores.
- Si habilitás otros diseños con `floating_only = false`, una ventana flotante conserva su tamaño y posición al trasladarla a un escritorio en mosaico del mismo monitor.

Si antes cargabas estos módulos desde system-config, quitá sus cuatro líneas de bindings.lua al actualizar. El setup de system-config lo hace automáticamente.

`bash tests/floating-move.sh` comprueba el traslado de una ventana flotante a un escritorio en mosaico, en una sesión privada.

### Distribuir ventanas y recuperar grupos

Con **Super + Z**, señalá una zona para ver el espacio que ocupará la ventana. Hacé clic para ubicarla. También podés usar **Tab** para cambiar de diseño, las **flechas** para elegir una zona y **Enter** para confirmar. **Esc** o un clic fuera del selector lo cierran. Con el observador de arrastres instalado, podés llevar la ventana hasta la zona desde su título o manteniendo **Super** y arrastrando desde cualquier punto de la ventana.

Para abrir el selector directamente al mover la ventana, acercá el puntero al centro del borde superior. En los laterales y abajo se previsualiza la mitad correspondiente. En las esquinas se muestra un cuadrante. Soltá para confirmar o alejate del borde para moverla libremente.

Cuando quede una zona libre, elegí la siguiente ventana entre las del mismo escritorio o pulsá **Esc** para terminar. También funciona con **Super + flechas**. Para un cuadrante mantené **Super** mientras combinás dos flechas y soltalo al terminar. Al ubicar dos o más ventanas, **Super + Tab** muestra el grupo como un escritorio en miniatura entre las demás ventanas. Al elegirlo, todas sus ventanas vuelven al frente juntas. Las ventanas también se pueden seleccionar por separado.

Para cambiar las proporciones del grupo, arrastrá el separador entre dos ventanas vecinas. Se ajustan juntas y el grupo se conserva sin modificar el diseño guardado. Los separadores aparecen solo cuando todas las ventanas del grupo están en primer plano. Si otra ventana se pone delante de cualquiera de ellas, todos los separadores se ocultan y dejan de recibir clics. Para recuperarlos, traé el grupo al frente desde **Super + Tab**. Con doble clic sobre el separador, vuelve a la proporción del diseño, por ejemplo al centro en las mitades o a dos tercios en **Dos tercios**.

Si estirás, encogés o movés una ventana del grupo hasta que sus bordes queden cerca de otras zonas, el grupo adopta ese diseño nuevo y encaja la ventana en su lugar. Por ejemplo, con tres cuadrantes ocupados, estirá uno sobre el cuadrante libre para convertirlo en una mitad. Si la ventana tapa otra del grupo, deja una zona que no es un rectángulo o vuelve a su misma zona, el grupo se disuelve y deja de aparecer en **Super + Tab**. Con el observador de arrastres, el grupo decide recién al soltar el botón aunque hagas una pausa a mitad del gesto. Sin él, la forma se evalúa cuando la ventana queda quieta medio segundo.

**Nuevo diseño** (**N**) abre el editor. Dividí las zonas en filas o columnas, arrastrá los separadores y guardá el resultado. Para modificar o eliminar un diseño guardado hacé clic en su nombre o seleccionalo y pulsá **E**. Se admiten seis diseños propios de hasta ocho zonas. Sus nombres y proporciones se guardan en `${XDG_STATE_HOME:-$HOME/.local/state}/omarchy-spaces/snap-layouts.json`. Los grupos duran hasta que se cierren sus ventanas o se reinicie el shell.

#### Activar las vistas previas de arrastre

El paso `omarchy_spaces` del setup de system-config compila el observador. Para una instalación independiente, con las dependencias de desarrollo de Hyprland, ejecutá lo siguiente desde el plugin y repetilo al actualizar Hyprland o hyprutils.

```bash
bash extras/snap/build.sh
hyprctl reload
```

El observador se compila para los paquetes locales y queda en la caché del usuario. Si no hay una compilación compatible, siguen funcionando el selector con clic, el editor, las sugerencias y los atajos. El observador avisa al shell cuando movés o redimensionás ventanas y detecta los clics para cerrar el selector mientras está abierto.

Con foco por clic (`input.follow_mouse = 0`), el observador también devuelve el puntero a la aplicación al salir del separador. El teclado sigue en la ventana activa.

`bash tests/run.sh` compara la geometría de Lua y la vista previa en 1.600 posiciones. También verifica el cierre del selector y, con Quickshell y jq instalados, la recuperación de los diseños después de errores de lectura o escritura.

Si están instalados Sway y Quickshell en Omarchy, la misma suite ejecuta el plugin en una sesión Wayland aislada para simular respuestas tardías del compositor.

`bash tests/snap-keyboard.sh` distribuye dos ventanas en mitades y recupera el grupo mientras se vuelve a abrir **Super + Tab**. `bash tests/overview-cancel.sh` comprueba que cancelar **Super + Tab** con **Esc** deja delante y con el foco la ventana que ya estaba activa. `bash tests/overview-spaces-bar.sh` comprueba que un solo gesto abre la vista con la barra de escritorios plegada, aunque antes se haya cerrado desplegada. `bash tests/overview-fullscreen.sh` revisa cuadro por cuadro que una ventana en pantalla completa no parpadee al empezar el gesto.

`bash tests/snap-cursor.sh` comprueba que el puntero llegue a la otra ventana y a sus controles sin cambiar el foco del teclado. Prueba mitades y tres columnas.

## Perfil Familiar y menú Inicio

Con el widget de Spaces en la barra, abrí **Inicio → Configuración → Usar perfil Familiar**. El clic derecho sobre Inicio abre Configuración directamente. El mismo control permite volver a Personal. Se guarda la barra y el dock de cada perfil en `$XDG_STATE_HOME/omarchy-spaces/profiles` (por defecto `~/.local/state/omarchy-spaces/profiles`). El tema se comparte.

Familiar usa ventanas flotantes, una barra superior, botones de colores a la izquierda y el dock abajo, que se oculta al abrir una aplicación. Conserva las aplicaciones fijadas. Para controlar las ventanas desde la barra instalá también [Taskbar 1.4 o posterior](https://github.com/guidomodarelli/omarchy-taskbar). Inicio y Buscar usan Python 3 y GIO (`python-gobject`, incluido en Omarchy) para abrir aplicaciones.

- **Reloj** muestra el día de la semana, el número, el mes abreviado y la hora de 24 horas en el idioma de Omarchy. Por ejemplo, «miércoles 7 ene 18:45». Un clic abre el calendario. Si ya usabas Familiar, el formato anterior se renueva al ejecutar el instalador del escritorio o al volver a elegir Familiar. Los demás formatos se conservan.
- **Inicio** reúne aplicaciones agrupadas por uso, búsqueda por categoría o nombre, favoritos, carpetas y hasta cuatro archivos locales recientes del historial XBEL. Usá ↑ y ↓ para seleccionar un resultado y Enter para abrirlo. Las opciones avanzadas abren el menú de Omarchy.
- En Familiar, **Buscar** y **Vista de tareas** están a la derecha, entre la batería del equipo (si la hay) y el reloj. Para separar esos botones en un diseño propio, agregá `{"id":"gmodarelli.spaces","spacesTools":true}` a `bar.layout.right` y conservá el widget original con los escritorios. Sin esa segunda instancia, los accesos se mantienen junto a Inicio.
- **Super+Shift+Espacio** queda libre en ambos perfiles para evitar ocultar la barra al buscar. Podés mostrarla u ocultarla desde **Apariencia**.
- **Vista de tareas** y **+** permiten elegir ventanas y crear escritorios. **Organizar** abre el selector de distribuciones. En Familiar también se abre dejando el puntero sobre el botón verde de una ventana flotante activa con barra de Spaces.
- **Inicio → Escritorio** y **Super+D** ocultan y recuperan las ventanas del escritorio actual. Las que ya estaban minimizadas se mantienen así.
- **Ctrl+Alt+Supr** abre Sesión. Cerrar sesión, reiniciar y apagar requieren confirmación. **Super+E** abre Archivos y **Alt+F4** cierra la ventana. En Familiar **Super+R** abre Inicio. **Super+L** bloquea en Familiar o con `floating_only`.

### Búsqueda rápida

En Familiar, hacé clic en la **lupa** de la barra o pulsá **Super+Espacio**. Escribí para buscar aplicaciones, ventanas abiertas, carpetas, archivos locales y opciones del sistema. Por ejemplo, «wifi» abre la configuración de red y «vista de tareas» muestra las ventanas. Los nombres admiten búsquedas sin tildes. Para una cuenta como `(120 + 80) / 4`, elegí el resultado para copiarlo.

- Un clic o **Enter** abre el resultado. Usá **↑** y **↓** para recorrer la lista. **Escape**, la **×**, un clic fuera del panel o repetir el atajo cierran la búsqueda.
- Desde dos caracteres se buscan nombres en Documentos, Descargas, Escritorio, Imágenes, Música y Videos dentro de tu carpeta personal. La búsqueda es local, se cancela al cambiar el texto y no mantiene un índice. Se excluyen entradas ocultas y enlaces. Hay límites de recorrido y de tiempo para que una carpeta grande no demore la interfaz.
- El perfil Personal mantiene su atajo de Omarchy. Si separaste los controles de la barra, también podés buscar con la lupa en ese perfil.

### Perfiles de cristal

La plantilla de cristal usa un 95 % de opacidad en paneles, menús y avisos. Quita el contorno de los paneles de la barra, Buscar, Inicio, los menús de grabación y recordatorios, las notificaciones y las ayudas. Se conserva el indicador de foco de las aplicaciones.
Al cargar el módulo de Qt de Spaces, los paneles reciben una sombra suave y la lista de redes Wi-Fi se acorta con desplazamiento. En la vista de tareas, un halo del color de acento identifica la ventana y el escritorio seleccionados. Los efectos no requieren sondeos ni reflejos dinámicos.

Spaces elige los efectos al iniciar o recargar Hyprland en Familiar y Personal. No sondea la GPU durante el uso. Los tres mantienen el color del tema y los atajos.

| Perfil | Desenfoque | Esquinas | Sombra |
| --- | --- | --- | --- |
| `efficient` | Desactivado | 12 px | Desactivada |
| `balanced` | 2 pasadas | 17 px | 26 px |
| `premium` | 3 pasadas | 20 px | 16 px |

En `auto` se estima la capacidad de la GPU de arranque con los datos que publica Linux en DRM. Un reloj máximo inferior a 900 MHz elige Eficiente. Con 4 GiB o más de memoria de video reportada se elige Premium. Si hay reloj conocido o una GPU NVIDIA se usa Equilibrado en los demás casos. Sin datos suficientes se elige Eficiente. En equipos híbridos la GPU de arranque puede diferir de la que dibuja el escritorio.

Para fijar un perfil en una máquina, agregá `glass = "premium",` a la tabla `omarchy_spaces_options` antes de cargar Spaces en `bindings.lua`. Omití la clave para volver al modo automático o usá `glass = false` para conservar la apariencia anterior a estos perfiles. Ejecutá `hyprctl reload`. El ahorro por renderizado por software de Omarchy tiene prioridad y apagar las animaciones también apaga el desenfoque y las sombras. Estos ajustes de Hyprland afectan a toda la sesión.

Al ejecutar el paso `omarchy_spaces` de system-config, el instalador del plugin completa las claves que falten en `shell.toml`. La primera vez en cada equipo activa Familiar con la búsqueda, el reloj, la barra y el dock de cristal, aunque la barra ya estuviera modificada. El diseño anterior, con sus widgets, queda guardado en Personal. También suma Claude al dock si está instalado. Después respeta el perfil que elijas y los cambios que hagas en la barra. Conserva aplicaciones fijadas, archivos enlazados y las preferencias de Hyprland. Si faltan el idioma o el fondo, usa español y la imagen de ondas incluida en Omarchy cuando está disponible. Solo sustituye el menú de ejemplo original.

En una instalación independiente, para el acabado translúcido, activá `omarchy bar background glassy` y `omarchy dock background glassy`. La plantilla opcional del plugin define la altura de la barra y la opacidad de los paneles. Si ya personalizaste `shell.toml`, integrá solo las claves que quieras conservar. El comando siguiente respeta un archivo existente.

```sh
cp -n ~/.config/omarchy/plugins/gmodarelli.spaces/extras/desktop/glass.toml ~/.config/omarchy/shell.toml
```

Si usás mosaicos y activás el primer escritorio flotante durante la sesión, Omarchy puede volver a encender las sombras hasta la siguiente recarga.

### Capturas de Flameshot

**Super + Alt + X** y **Super + Shift + X** ejecutan `flameshot gui`. La selección de región se abre a pantalla completa en el monitor de destino, incluso en escritorios flotantes. La configuración de Flameshot conserva su tamaño normal.

### Consola Quake

**Super + acento grave** muestra u oculta la terminal del panel superior. Si está vacía, el selector de `fzf` aparece dentro de la terminal. **Enter** abre Codex, **↓** y **Enter** abren Claude y **Esc** cancela. Mientras la conversación siga abierta, el atajo vuelve a ella directamente.

Al hacer clic en un aviso nuevo de caída de Omarchy, se abre el mismo selector en una terminal de diagnóstico independiente. El agente elegido recibe los datos originales del fallo. La elección no modifica el agente predeterminado ni la conversación de Quake. El servicio toma el cambio al iniciar sesión o con `systemctl --user try-restart omarchy-crash-watch.service` si ya está instalado el filtro de Spaces.

En Hyprland 0.57, ejecutá `bash extras/quake/build.sh` y después `hyprctl reload` para que las dos esquinas superiores queden rectas y las inferiores conserven el radio del tema. La extensión usa la cola de dibujo interna de esa versión. Después de actualizar Hyprland o hyprutils, Spaces deja de cargar las compilaciones incompatibles y conserva el redondeo del tema en las cuatro esquinas hasta que haya una compilación compatible.

Si se cierra el selector de agentes de Omarchy sin elegir ninguno, la consola vacía se cierra con él para no dejar el escritorio oscurecido.

La prueba `bash tests/agent-console.sh` usa un escritorio aislado y verifica la geometría del panel, sus esquinas, la selección por teclado y la continuidad de la terminal.

### Atajos de zoom

Spaces quita los atajos de Omarchy para acercar la pantalla (**Super + Ctrl + Z**) y volver al tamaño normal (**Super + Ctrl + Alt + Z**), que se aprietan sin querer.

### Desplazamiento de Folio

`bash extras/folio/install.sh` compila un complemento de Qt que mantiene visible la barra de desplazamiento entre pasos de rueda y vuelve al modo automático tras 550 ms. Necesita `cmake`, `make`, `gcc`, `folio`, `qt6-declarative` y `python`. Antes de reemplazar la copia del usuario prueba las vistas de columnas, lista y grilla en el Folio instalado. No modifica el binario ni el tema.

Con el complemento instalado, **Super + Shift + F** abre Folio y **Super + Alt + Shift + F** lo abre en la carpeta de la terminal. Se conservan los eventos del touchpad, el arrastre y el zoom de Folio. Una ventana ya abierta sigue con la versión que cargó al arrancar. Repetí la instalación tras actualizar Qt o Folio.

Para desactivarlo, mové `generic/libfolio-scroll.so` fuera de `${XDG_DATA_HOME:-$HOME/.local/share}/system-config/folio-scroll/`. Los accesos siguen abriendo Folio directamente. La carpeta conserva ese nombre porque los lanzadores ya instalados apuntan ahí.

### Foco del mouse

El foco cambia con un clic, no al pasar el mouse por encima, y el puntero no salta al cambiar de ventana con el teclado. Para conservar los valores de Omarchy, definí antes de cargar Spaces:

```lua
omarchy_spaces_options = { focus_follows_mouse = true }
```

### Ventanas nuevas desde el dock

`bash extras/dock/install.sh` activa un servicio de usuario que agrega `X-Omarchy-Dock-Click=new` a los lanzadores visibles, al iniciar sesión y cada vez que cambian. Conserva los lanzadores locales y actualiza o retira las copias de sistema mientras nadie las edite. Claude Desktop sin argumentos abre una ventana de Code. Con `--folio-only` mantiene al día solo el lanzador de Folio, que hace falta después de instalar su complemento.

### Enlaces en el escritorio actual

`bash extras/links/install.sh` hace que los enlaces se abran en el escritorio donde estás. Si ahí no hay una ventana del navegador, abre una nueva. Sin una URL, en modo privado o fuera de Hyprland se conserva el comportamiento de Omarchy.

### Aviso de huella

En los equipos con lector y huellas registradas, `bash extras/fingerprint/install.sh` activa un aviso en pantalla cuando `sudo` espera la huella. Necesita `python-gobject` y `quickshell`. No modifica `sudo` ni PAM. Con el aviso instalado, el botón de encendido reactiva el lector si la sesión está bloqueada; si no, abre el menú de energía como siempre.

Ejecutá estos tres instaladores desde `~/.config/omarchy/plugins/gmodarelli.spaces`: los lanzadores y servicios guardan esa ruta.
