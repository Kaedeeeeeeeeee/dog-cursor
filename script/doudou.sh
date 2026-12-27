#!/usr/bin/env bash
# Use the shared Swift executables, with a dedicated bundle and destination.
set -euo pipefail
exec "$(dirname "$0")/redcollar.sh" "${1:---build}" --doudou
