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
