# BASH_ENV exclusivo del observador. Los procesos hijos no deben heredarlo.
unset BASH_ENV
journalctl() {
  # Filtrar antes de la deduplicación por nombre. Conservar los avisos de
  # memoria y cualquier evento sin una unidad de prueba inequívoca.
  command journalctl "$@" | filter_crashes
}
filter_crashes() {
  jq --unbuffered -c '
    select((.MESSAGE_ID == "fc2e22bc6ee647b6b90729ab34a250b1" and
      (.COREDUMP_USER_UNIT | strings // "" | test("^spaces-test-[a-f0-9-]{36}\\.scope$"))) | not)'
}

# Conservar el aviso original y sus argumentos. Solo los diagnósticos de
# caídas necesitan elegir agente. Los avisos de memoria pasan sin cambios.
omarchy-notification-send() {
  local hook="${BASH_SOURCE[0]%/*}/crash-agent.bash"
  if (( $# >= 6 )) && [[ ${@: -6:1} == --exec && ${@: -5:1} == omarchy-agent-crash && ${@: -4:1} =~ ^[0-9]+$ ]]; then
    command omarchy-notification-send "${@:1:$#-5}" env "BASH_ENV=$hook" "${@: -5}"
  else
    command omarchy-notification-send "$@"
  fi
}
