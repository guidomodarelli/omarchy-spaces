#!/usr/bin/env bash
# El selector y el agente comparten la terminal que ya abrió Quake.
set -eu
if [[ ! -t 0 || ! -t 2 ]]; then
  echo "El selector de Quake necesita una terminal interactiva." >&2
  exit 2
fi

# Ignorar las preferencias de búsqueda del shell para mantener Codex primero.
choice=$(printf '%s\n' Codex Claude | FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= \
  fzf --no-input --reverse --no-sort --no-multi --no-scrollbar --margin=1,3 --highlight-line \
    --header='¿Qué agente querés abrir?' --pointer='›' --header-first \
    --footer='↑↓ Elegir   Enter Abrir   Esc Cancelar') || {
  status=$?
  if [[ $status != 130 ]]; then
    notify-send "Consola Quake" "No se pudo abrir el selector. Verificá que fzf esté instalado."
  fi
  exit "$status"
}

case "$choice" in
  Codex) exec omarchy-agent --inline --agent codex ;;
  Claude) exec omarchy-agent --inline --agent claude ;;
esac
