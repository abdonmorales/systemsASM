#!/bin/sh
# Assemble os.asm and run the tests headlessly with the installed LC3Tools app.
set -eu
app=${LC3TOOLS_APP:-/Applications/LC3Tools.app}
ELECTRON_RUN_AS_NODE=1 exec "$app/Contents/MacOS/LC3Tools" "$(dirname "$0")/os.js"
