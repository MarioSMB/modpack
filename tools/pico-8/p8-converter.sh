#!/usr/bin/env bash
# PICO-8 Cart Converter: converts .p8.png carts into .p8 files for the SMB Game Boy.
# Options: --browser (normal browser tab), --no-open, --port N, --keep-alive
set -euo pipefail
if ! command -v node >/dev/null 2>&1; then
	echo "Node.js 20 or newer is required. Install it from https://nodejs.org/ and try again." >&2
	exit 1
fi
exec node "$(dirname "$0")/converter-gui/server.mjs" "$@"
