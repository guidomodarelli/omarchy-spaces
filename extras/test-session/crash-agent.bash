# omarchy-agent-crash prepara los datos del fallo y ejecuta omarchy-agent.
# Intervenir solo en ese último paso y no propagar el hook a la terminal.
if [[ ${0##*/} == omarchy-agent-crash ]]; then
  return 0
fi
unset BASH_ENV
if [[ ${0##*/} == omarchy-agent && ${1:-} == --pick && ${2:-} == --prompt && $# == 3 ]]; then
  exec omarchy-launch-tui --app-id=org.omarchy.agent --title=Diagnóstico \
    bash "${BASH_SOURCE[0]%/*}/../../hypr/choose-agent.sh" --prompt "$3"
fi
