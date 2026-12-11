"""
Capacidades de la terminal y medidas de texto, compartidas por los CLIs de system-config (`emu`, `me`).

Precedencia del color, por stream (stdout y stderr se deciden por separado):
  1. Modo agente (Claude Code, Codex, Hermes o `<TOOL>_AGENT=1`) → texto plano, aunque haya terminal y `FORCE_COLOR`.
  2. `NO_COLOR` no vacía o `TERM=dumb`      → texto plano, aunque esté `FORCE_COLOR`.
  3. `FORCE_COLOR=0` o `false`              → texto plano.
  4. Otro `FORCE_COLOR` (1, 2, 3 u otro)    → color (16, 256, truecolor; 16 si no es 1-3), aun sin terminal o en CI.
  5. `CI` definida (distinta de 0 y false)  → texto plano.
  6. El stream no es una terminal          → texto plano.
  7. Si no: truecolor con `COLORTERM=truecolor|24bit`, 256 si `TERM` dice 256 (Terminal.app), 16 en el resto.
La animación (spinner, `\\r`) necesita además que el stream sea una terminal: con `FORCE_COLOR` por pipe, hay color pero
no animación.

Ancho: tablas, recuadros y la ayuda miden como máximo MAXIMUM_LAYOUT_COLUMNS, o el ancho de la terminal si es menor.
Se mide sobre el stream donde se dibuja (stderr para la interfaz), con respaldo a `COLUMNS` y a 80.
"""
import io
import os
import re
import shlex
import sys
import unicodedata
from typing import Callable, List, Mapping, Optional, Sequence, Tuple

Color = Tuple[int, int, int]

DEPTH_PLAIN = 1
DEPTH_16 = 4
DEPTH_256 = 8
DEPTH_TRUECOLOR = 24
FORCE_COLOR_DEPTHS = {"1": DEPTH_16, "2": DEPTH_256, "3": DEPTH_TRUECOLOR}
FALSE_VALUES = ("0", "false")
TRUE_VALUES = ("1", "true")
TRUECOLOR_TERMS = ("truecolor", "24bit")
TERM_256_MARKER = "256"

MAXIMUM_LAYOUT_COLUMNS = 80
FALLBACK_COLUMNS = 80
COLUMNS_ENVIRONMENT_VARIABLE = "COLUMNS"

# Señales de agente: (variable, valor esperado) o None si alcanza con que no esté vacía. Vistas en sesiones reales el
# 2026-11-13 (AI_AGENT y CLAUDECODE en Claude Code; CODEX_* en `codex exec`); HERMES_AGENT, sin verificar.
AGENT_ENVIRONMENT_SIGNALS = (
	("AI_AGENT", None),
	("CLAUDECODE", "1"),
	("CODEX_SESSION_ID", None),
	("CODEX_THREAD_ID", None),
	("HERMES_AGENT", "true"),
)

ANSI_RESET = "\033[0m"
ANSI_ESCAPE_PATTERN = re.compile(r"(\033\[[0-9;?]*[A-Za-z])")
WIDE_EAST_ASIAN_WIDTHS = ("W", "F")
# Desde acá, los pictogramas (emojis) ocupan dos columnas aunque Unicode no los marque como anchos.
EMOJI_FIRST_CODE_POINT = 0x1F300
# Unión de emojis y selectores de variante: no ocupan columnas propias.
ZERO_WIDTH_CHARACTERS = frozenset({"‍", "︎", "️"})
ELLIPSIS = "…"

# Los 16 colores básicos (xterm) y sus códigos SGR de primer plano, para elegir el más cercano.
BASIC_COLORS = (
	((0, 0, 0), 30), ((205, 0, 0), 31), ((0, 205, 0), 32), ((205, 205, 0), 33),
	((0, 0, 238), 34), ((205, 0, 205), 35), ((0, 205, 205), 36), ((229, 229, 229), 37),
	((127, 127, 127), 90), ((255, 0, 0), 91), ((0, 255, 0), 92), ((255, 255, 0), 93),
	((92, 92, 255), 94), ((255, 0, 255), 95), ((0, 255, 255), 96), ((255, 255, 255), 97),
)
CUBE_LEVELS = (0, 95, 135, 175, 215, 255)
CUBE_FIRST_INDEX = 16
GRAY_FIRST_INDEX = 232
GRAY_STEPS = 24

# Recuadros: el resumen.
BOX_TOP_LEFT, BOX_TOP_RIGHT, BOX_BOTTOM_LEFT, BOX_BOTTOM_RIGHT = "╭", "╮", "╰", "╯"
BOX_HORIZONTAL, BOX_VERTICAL = "─", "│"
# Borde, espacio, contenido, espacio, borde: lo que el recuadro suma alrededor del contenido.
BOX_FRAME_COLUMNS = 4
VERSION_PREFIX = "v"
SUMMARY_LABEL_GAP = 2

# Roles que reciben los pintores de `render_launcher` y `render_summary_box`.
ROLE_BORDER = "border"
ROLE_NAME = "name"
ROLE_VERSION = "version"
ROLE_TEXT = "text"
ROLE_TITLE = "title"
ROLE_LABEL = "label"

# Roles propios del lanzador: la versión de la línea de meta (acento en negrita) y la descripción (atenuada).
ROLE_LAUNCHER_VERSION = "launcher-version"
ROLE_DESCRIPTION = "description"

Painter = Callable[[str, str], str]

# Lanzador: el nombre en letras de bloque de 2 filas, del mismo ancho por carácter y sin distinguir mayúsculas.
LAUNCHER_FONT = {
	"a": ("▄▀█", "█▀█"), "b": ("█▄▄", "█▄█"), "c": ("█▀▀", "█▄▄"), "d": ("█▀▄", "█▄▀"), "e": ("█▀▀", "██▄"),
	"f": ("█▀▀", "█▀ "), "g": ("█▀▀", "█▄█"), "h": ("█ █", "█▀█"), "i": ("█", "█"), "j": ("  █", "█▄█"),
	"k": ("█▄▀", "█ █"), "l": ("█  ", "█▄▄"), "m": ("█▀▄▀█", "█ ▀ █"), "n": ("█▄ █", "█ ▀█"), "o": ("█▀█", "█▄█"),
	"p": ("█▀█", "█▀▀"), "q": ("█▀█", "▀▀█"), "r": ("█▀█", "█▀▄"), "s": ("█▀", "▄█"), "t": ("▀█▀", " █ "),
	"u": ("█ █", "█▄█"), "v": ("█ █", "▀▄▀"), "w": ("█ █ █", "▀▄▀▄▀"), "x": ("▀▄▀", "█ █"), "y": ("█▄█", " █ "),
	"z": ("▀█", "█▄"), "0": ("█▀█", "█▄█"), "1": ("▄█", " █"), "2": ("▀█", "█▄"), "3": ("▀▀█", "▄██"),
	"4": ("█ █", "▀▀█"), "5": ("█▀", "▄█"), "6": ("█▄▄", "█▄█"), "7": ("▀▀█", "  █"), "8": ("███", "█▄█"),
	"9": ("█▀█", "▀▀█"), "-": ("▄▄", "  "), "_": ("  ", "▄▄"), ".": (" ", "▄"), " ": ("  ", "  "),
}
LAUNCHER_LETTER_GAP = " "
LAUNCHER_ROW_COUNT = 2
# La fila de abajo va corrida dos columnas en la diagonal: el degradé y el brillo caen inclinados.
LAUNCHER_ROW_SHIFT = 2
LAUNCHER_META_SEPARATOR = "·"
WordmarkPainter = Callable[[Sequence[str]], List[str]]


# Comillas del comando para copiar: simples en POSIX (dejan el valor literal) y dobles en Windows, donde cmd.exe no
# entiende las simples. En Windows, un argumento solo con estos caracteres va sin comillas.
WINDOWS_PLATFORM = "win32"
WINDOWS_SAFE_ARGUMENT_PATTERN = re.compile(r"^[A-Za-z0-9_\-.,/:\\=@+%~]+$")
WINDOWS_QUOTE = '"'
WINDOWS_ESCAPED_QUOTE = '\\"'


def quote_argument(argument: str, platform: str = sys.platform) -> str:
	"""Un argumento listo para pegar en la terminal de la plataforma."""
	if platform != WINDOWS_PLATFORM:
		return shlex.quote(argument)
	if argument and WINDOWS_SAFE_ARGUMENT_PATTERN.match(argument):
		return argument
	return WINDOWS_QUOTE + argument.replace(WINDOWS_QUOTE, WINDOWS_ESCAPED_QUOTE) + WINDOWS_QUOTE


def quote_command(parts: Sequence[str], platform: str = sys.platform) -> str:
	return " ".join(quote_argument(part, platform) for part in parts)


def plain_painter(text: str, role: str) -> str:
	return text


def is_agent_session(environment: Mapping[str, str] = os.environ, override_variable: Optional[str] = None) -> bool:
	"""Bajo un agente no se pregunta ni se decora. `<TOOL>_AGENT=1` lo fuerza y `=0` lo apaga, aunque haya señales."""
	if override_variable:
		override = environment.get(override_variable, "").strip().lower()
		if override in FALSE_VALUES:
			return False
		if override in TRUE_VALUES:
			return True
	for name, expected in AGENT_ENVIRONMENT_SIGNALS:
		value = environment.get(name, "").strip().lower()
		if value and (expected is None or value == expected):
			return True
	return False


def color_depth(stream, environment: Mapping[str, str] = os.environ, agent_override_variable: Optional[str] = None) -> int:
	"""Profundidad de color del stream: 1 (texto plano), 4, 8 o 24 bits. Ver la precedencia arriba."""
	if is_agent_session(environment, agent_override_variable):
		return DEPTH_PLAIN
	if environment.get("NO_COLOR") or environment.get("TERM") == "dumb":
		return DEPTH_PLAIN
	force_color = environment.get("FORCE_COLOR", "")
	if force_color.lower() in FALSE_VALUES:
		return DEPTH_PLAIN
	if force_color:
		return FORCE_COLOR_DEPTHS.get(force_color, DEPTH_16)
	if environment.get("CI", "").lower() not in ("", *FALSE_VALUES):
		return DEPTH_PLAIN
	if not is_terminal(stream):
		return DEPTH_PLAIN
	if environment.get("COLORTERM", "").lower() in TRUECOLOR_TERMS:
		return DEPTH_TRUECOLOR
	if TERM_256_MARKER in environment.get("TERM", ""):
		return DEPTH_256
	return DEPTH_16


def is_terminal(stream) -> bool:
	try:
		return hasattr(stream, "isatty") and stream.isatty()
	except ValueError:  # stream cerrado
		return False


def terminal_columns(stream, environment: Mapping[str, str] = os.environ) -> int:
	"""Columnas del stream donde se dibuja. `shutil.get_terminal_size()` mira stdout: con `tool > archivo` daría 80."""
	try:
		return os.get_terminal_size(stream.fileno()).columns
	except (AttributeError, OSError, ValueError, io.UnsupportedOperation):
		pass
	columns = environment.get(COLUMNS_ENVIRONMENT_VARIABLE, "")
	return int(columns) if columns.isascii() and columns.isdigit() and int(columns) > 0 else FALLBACK_COLUMNS


def layout_width(stream, environment: Mapping[str, str] = os.environ) -> int:
	"""Ancho de tablas, recuadros y ayuda: el de la terminal, hasta MAXIMUM_LAYOUT_COLUMNS."""
	return min(terminal_columns(stream, environment), MAXIMUM_LAYOUT_COLUMNS)


def _distance(first: Sequence[int], second: Sequence[int]) -> int:
	return sum((first[channel] - second[channel]) ** 2 for channel in range(3))


def _ansi256(color: Sequence[int]) -> int:
	cube = [min(range(len(CUBE_LEVELS)), key=lambda level: abs(CUBE_LEVELS[level] - channel)) for channel in color]
	cube_color = tuple(CUBE_LEVELS[level] for level in cube)
	gray_step = min(GRAY_STEPS - 1, max(0, round((sum(color) / 3 - 8) / 10)))
	gray = (8 + gray_step * 10,) * 3
	if _distance(color, gray) < _distance(color, cube_color):
		return GRAY_FIRST_INDEX + gray_step
	return CUBE_FIRST_INDEX + 36 * cube[0] + 6 * cube[1] + cube[2]


def foreground(color: Sequence[int], depth: int) -> str:
	"""Parámetro SGR de primer plano para esa profundidad (sin `\\033[` ni `m`)."""
	if depth >= DEPTH_TRUECOLOR:
		return f"38;2;{color[0]};{color[1]};{color[2]}"
	if depth >= DEPTH_256:
		return f"38;5;{_ansi256(color)}"
	return str(min(BASIC_COLORS, key=lambda basic: _distance(color, basic[0]))[1])


def strip_ansi(text: str) -> str:
	return ANSI_ESCAPE_PATTERN.sub("", text)


def character_width(character: str) -> int:
	if unicodedata.combining(character) or character in ZERO_WIDTH_CHARACTERS:
		return 0
	if ord(character) >= EMOJI_FIRST_CODE_POINT or unicodedata.east_asian_width(character) in WIDE_EAST_ASIAN_WIDTHS:
		return 2
	return 1


def visible_width(text: str) -> int:
	return sum(character_width(character) for character in strip_ansi(text))


def slice_visible(text: str, width: int) -> str:
	"""Prefijo que entra en `width` columnas, con al menos un carácter. Los escapes miden 0 y van enteros; si se cortó
	un texto pintado, cierra el color."""
	used, prefix, has_escapes, was_cut = 0, "", False, False
	for part in ANSI_ESCAPE_PATTERN.split(text):
		if ANSI_ESCAPE_PATTERN.fullmatch(part):
			if not was_cut:
				prefix += part
			has_escapes = True
			continue
		for character in part:
			if was_cut:
				break
			character_columns = character_width(character)
			if used and used + character_columns > width:
				was_cut = True
				break
			used += character_columns
			prefix += character
	return prefix + ANSI_RESET if was_cut and has_escapes else prefix


def truncate_visible(text: str, width: int) -> str:
	"""Corta a `width` columnas con `…`. Solo para lo decorativo (spinner, menú): un dato se parte, no se corta."""
	if visible_width(text) <= width:
		return text
	return slice_visible(text, max(width - 1, 1)) + ELLIPSIS


def wrap_visible(text: str, width: int) -> List[str]:
	"""Parte en palabras en líneas de hasta `width` columnas. Una palabra más ancha que la línea (una ruta, un ID) va
	sola y entera en su renglón, aunque se pase: partirla rompería el copiado. No pierde nada."""
	width = max(width, 1)
	lines: List[str] = []
	line = ""
	for word in text.split(" "):
		candidate = f"{line} {word}" if line else word
		if visible_width(candidate) <= width:
			line = candidate
			continue
		if line:
			lines.append(line)
		line = word
	lines.append(line)
	return lines


def longest_word_width(text: str) -> int:
	return max((visible_width(word) for word in text.split(" ")), default=0)


def fit_column_widths(natural_widths: Sequence[int], minimum_widths: Sequence[int], available_width: int) -> List[int]:
	"""Achica primero las columnas más anchas, sin bajar del mínimo de cada una (su palabra más larga). Si la suma
	sigue pasándose de `available_width`, la tabla no entra y hay que apilarla."""
	widths = list(natural_widths)
	excess = sum(widths) - available_width
	for column in sorted(range(len(widths)), key=lambda index: widths[index], reverse=True):
		if excess <= 0:
			break
		reduction = min(excess, widths[column] - minimum_widths[column])
		widths[column] -= reduction
		excess -= reduction
	return widths


def wrap_rows(rows: Sequence[Tuple[str, str]], width: int) -> List[str]:
	"""Filas `etiqueta  valor` alineadas; un valor largo sigue en la línea de abajo, bajo el valor. Para resúmenes."""
	label_width = max(visible_width(label) for label, _ in rows)
	value_width = max(width - label_width - SUMMARY_LABEL_GAP, 1)
	lines = []
	for label, value in rows:
		for index, part in enumerate(wrap_visible(value, value_width)):
			shown = label if index == 0 else ""
			lines.append(f"{shown}{' ' * (label_width - visible_width(shown))}{' ' * SUMMARY_LABEL_GAP}{part}")
	return lines


def _box_row(content: str, inner_width: int, paint: Painter) -> str:
	"""Una fila con borde. Si el contenido no entra (un dato que no se parte), va entero y sin borde."""
	if visible_width(content) > inner_width:
		return content
	padding = " " * (inner_width - visible_width(content))
	return f"{paint(BOX_VERTICAL, ROLE_BORDER)} {content}{padding} {paint(BOX_VERTICAL, ROLE_BORDER)}"


def render_summary_box(title: str, rows: Sequence[Tuple[str, str]], maximum_width: int, paint: Painter = plain_painter) -> List[str]:
	"""Recuadro con el título en el borde y filas `etiqueta  valor`. Un valor largo sigue debajo; uno que no se puede
	partir (una ruta) va entero en su renglón, sin borde."""
	natural = max(visible_width(line) for line in wrap_rows(rows, 10 ** 6))
	title_width = visible_width(title) + 2
	inner_width = max(min(max(natural, title_width), maximum_width - BOX_FRAME_COLUMNS), title_width)
	lines = wrap_rows(rows, inner_width)
	# `╭─ título ─…─╮` mide lo mismo que las filas: inner_width más el marco.
	top_fill = BOX_HORIZONTAL * max(inner_width - title_width + 1, 1)
	top = paint(f"{BOX_TOP_LEFT}{BOX_HORIZONTAL} ", ROLE_BORDER) + paint(title, ROLE_TITLE) + paint(f" {top_fill}{BOX_TOP_RIGHT}", ROLE_BORDER)
	output = [top]
	label_width = max(visible_width(label) for label, _ in rows)
	for line in lines:
		label, rest = line[:label_width], line[label_width:]
		output.append(_box_row(paint(label, ROLE_LABEL) + rest, inner_width, paint))
	output.append(paint(f"{BOX_BOTTOM_LEFT}{BOX_HORIZONTAL * (inner_width + 2)}{BOX_BOTTOM_RIGHT}", ROLE_BORDER))
	return output


# ---------- lanzador ----------

def wordmark_rows(name: str) -> Optional[List[str]]:
	"""Las 2 filas del nombre en letras de bloque, o None si algún carácter no está en la fuente."""
	glyphs = [LAUNCHER_FONT.get(character) for character in name.lower()]
	if not glyphs or None in glyphs:
		return None
	return [LAUNCHER_LETTER_GAP.join(glyph[row] for glyph in glyphs) for row in range(LAUNCHER_ROW_COUNT)]


def wordmark_last_diagonal(rows: Sequence[str]) -> int:
	"""La última diagonal del wordmark (columna más el corrimiento de su fila): el recorrido del degradé y del brillo."""
	return max(len(rows[0]) - 1 + LAUNCHER_ROW_SHIFT * (len(rows) - 1), 1)


def mix_colors(start: Sequence[int], end: Sequence[int], ratio: float) -> Color:
	return tuple(round(channel + (end[index] - channel) * ratio) for index, channel in enumerate(start))


def gradient_color(stops: Sequence[Color], ratio: float) -> Color:
	"""El color en `ratio` (0 a 1) de un degradé con varias paradas."""
	if len(stops) < 2:
		return tuple(stops[0])
	position = min(max(ratio, 0.0), 1.0) * (len(stops) - 1)
	start = min(int(position), len(stops) - 2)
	return mix_colors(stops[start], stops[start + 1], position - start)


def paint_wordmark(rows: Sequence[str], stops: Sequence[Color], accent: Color, depth: int, band_center: Optional[float] = None, highlight: Optional[Color] = None, band_columns: int = 7) -> List[str]:
	"""
	El wordmark pintado. Con 24 bits, degradé en diagonal y, con `band_center`, la franja del brillo aclara las celdas
	cercanas a esa diagonal. Con menos profundidad, el acento en negrita. Con profundidad 1, sin escapes.
	"""
	if depth <= DEPTH_PLAIN:
		return list(rows)
	if depth < DEPTH_TRUECOLOR:
		return [f"[1;{foreground(accent, depth)}m{row}{ANSI_RESET}" for row in rows]
	last_diagonal = wordmark_last_diagonal(rows)
	painted = []
	for row_index, row in enumerate(rows):
		cells = []
		for column, cell in enumerate(row):
			if cell == " ":
				cells.append(cell)
				continue
			diagonal = column + LAUNCHER_ROW_SHIFT * row_index
			color = gradient_color(stops, diagonal / last_diagonal)
			if band_center is not None and highlight is not None:
				closeness = max(0.0, 1 - abs(diagonal - band_center) / band_columns)
				color = mix_colors(color, highlight, closeness ** 2)
			cells.append(f"[{foreground(color, depth)}m{cell}")
		painted.append("".join(cells) + ANSI_RESET)
	return painted


def render_launcher(name: str, version: str, description: Sequence[str], maximum_width: int, paint: Painter = plain_painter, wordmark_painter: Optional[WordmarkPainter] = None) -> Tuple[List[str], Optional[List[str]]]:
	"""
	Lanzador: el nombre como wordmark de 2 filas y, debajo, la línea de meta (versión, `·` y qué hace, partida al ancho);
	cada línea más de `description` sigue alineada debajo. Sin `wordmark_painter` (sin color), texto plano:
	`nombre v1.2.0` y la descripción debajo. Si el wordmark no entra o el nombre trae un carácter que la fuente no
	tiene, el nombre va en una línea con la versión al lado. Devuelve (líneas, filas del wordmark o None).
	"""
	width = max(min(maximum_width, MAXIMUM_LAYOUT_COLUMNS), 1)
	version_label = f"{VERSION_PREFIX}{version}"
	if wordmark_painter is None:
		return [f"{name} {version_label}", *(part for line in description for part in wrap_visible(line, width))], None
	rows = wordmark_rows(name)
	if not rows or visible_width(rows[0]) > width:
		title = f"{paint(name, ROLE_NAME)} {paint(version_label, ROLE_VERSION)}"
		return [title, *(paint(part, ROLE_DESCRIPTION) for line in description for part in wrap_visible(line, width))], None
	# La descripción sigue a la versión; si se parte, sus renglones quedan alineados debajo de su primera palabra.
	prefix_width = visible_width(version_label) + len(LAUNCHER_META_SEPARATOR) + 2
	first_prefix = f"{paint(version_label, ROLE_LAUNCHER_VERSION)} {paint(LAUNCHER_META_SEPARATOR, ROLE_LABEL)} "
	meta_lines = []
	for line in description:
		for part in wrap_visible(line, max(width - prefix_width, 1)):
			prefix = first_prefix if not meta_lines else " " * prefix_width
			meta_lines.append(prefix + paint(part, ROLE_DESCRIPTION))
	return [*wordmark_painter(rows), *meta_lines], rows

