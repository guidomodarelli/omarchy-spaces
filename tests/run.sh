#!/bin/bash
# Runs every test of the plugin from the repository root.
set -euo pipefail
cd "$(dirname "$0")/.."
node --test tests/*.test.mjs
for test_file in tests/*_test.lua; do
  lua "$test_file"
done
python3 -m unittest discover -s extras/touchpad-pinch/tests -p 'test_*.py'
