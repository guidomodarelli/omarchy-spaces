#!/usr/bin/env bash
# El selector y el agente comparten la terminal abierta por Quake o por el aviso.
set -eu
header='¿Qué agente querés abrir?'
if (( $# )); then
  if [[ $# != 2 || $1 != --prompt || -z ${2:-} ]]; then
    echo "El diagnóstico necesita un mensaje de Omarchy." >&2
    exit 2
  fi
  header='¿Con qué agente querés diagnosticar la caída?'
fi
if [[ ! -t 0 || ! -t 2 ]]; then
  echo "El selector de agentes necesita una terminal interactiva." >&2
  exit 2
fi

# Ignorar las preferencias de búsqueda del shell para mantener Codex primero.
choice=$(printf '%s\n' Codex Claude | FZF_DEFAULT_OPTS= FZF_DEFAULT_OPTS_FILE= \
  fzf --no-input --reverse --no-sort --no-multi --no-scrollbar --margin=1,3 --highlight-line \
    --header="$header" --pointer='›' --header-first \
    --footer='↑↓ Elegir   Enter Abrir   Esc Cancelar') || {
  status=$?
  if [[ $status != 130 ]]; then
    notify-send "Agentes" "No se pudo abrir el selector. Verificá que fzf esté instalado."
  fi
  exit "$status"
}

case "$choice" in
  Codex) exec omarchy-agent --inline --agent codex "$@" ;;
  Claude) exec omarchy-agent --inline --agent claude "$@" ;;
esac
