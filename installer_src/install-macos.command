#!/bin/sh
set -eu

# Двойной клик в Finder запускает интерактивное меню установки/отката.
# Аргументы CLI (--install, --uninstall, --status, --game-dir) передаются напрямую в install-macos.sh.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
cd "$SCRIPT_DIR"

if [ $# -eq 0 ]; then
    exec sh "$SCRIPT_DIR/install-macos.sh" --interactive
fi

exec sh "$SCRIPT_DIR/install-macos.sh" "$@"
