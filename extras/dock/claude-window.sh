#!/bin/bash
# Los enlaces y archivos deben llegar intactos al manejador de Claude.
if (( $# )); then
  exec claude-desktop "$@"
fi
exec claude-desktop 'claude://code/new?window=new&source=desktop_action'
