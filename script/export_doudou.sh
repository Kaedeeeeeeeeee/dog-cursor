#!/usr/bin/env bash
# Do not touch either earlier edition's renders.
set -euo pipefail
exec "$(dirname "$0")/export_redcollar.sh" "${1:-all}" --doudou
