#!/bin/bash
# Installs the udev rule that lets the active session read touchpads (and only
# touchpads), so the touchpad helper can catch the three-finger swipes that
# libinput reads as a pinch. Applies it to the touchpads already connected.
set -euo pipefail

rule_name="70-omarchy-spaces-touchpad-uaccess.rules"
rule_source="$(cd "$(dirname "$0")" && pwd)/$rule_name"
rules_directory="${UDEV_RULES_DIR:-/etc/udev/rules.d}"
rule_target="$rules_directory/$rule_name"

if [[ -f $rule_target ]] && cmp -s -- "$rule_source" "$rule_target"; then
  echo "The touchpad udev rule is already installed at $rule_target."
  exit 0
fi

echo "Installing $rule_target (needs sudo)..."
sudo install -d -m 0755 "$rules_directory"
sudo install -m 0644 "$rule_source" "$rule_target"
if ! sudo udevadm control --reload || ! sudo udevadm trigger --subsystem-match=input --action=change; then
  echo "The rule is installed but could not be applied now; it applies after a reboot." >&2
  exit 1
fi
echo "Done. Reload Hyprland (hyprctl reload) to start the touchpad helper."
