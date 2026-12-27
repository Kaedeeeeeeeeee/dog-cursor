#!/usr/bin/env bash
set -euo pipefail
exec "$(dirname "$0")/redcollar.sh" "${1:---build}" --desktop
