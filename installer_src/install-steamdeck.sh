#!/bin/sh
set -eu

# Defilade - Русификатор v1.2 (Steam Deck / Linux Proton)
# Устанавливает neoru_loc/, безопасный загрузчик libsentry и запись NeoLocRu в override.cfg.

APP_ID="5246700"
GAME_EXE="Defilade.exe"
PCK_FILE="Defilade.pck"
SENTRY_DLL="libsentry.windows.release.x86_64.dll"
SENTRY_ORIG="libsentry_orig.dll"
BACKUP_DIR="ru_backup_orig"
STATE_FILE="defilade_loader_state.json"

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
PAYLOAD_DIR="$SCRIPT_DIR/payload"

MODE="install"
GAME_DIR=""

usage() {
    cat <<EOF
Defilade - Русификатор (Steam Deck / Linux Proton)

Использование:
  sh install-steamdeck.sh [путь_к_папке_игры]
  sh install-steamdeck.sh --uninstall [путь_к_папке_игры]
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall|-u)
            MODE="uninstall"
            shift
            ;;
        --help|-h)
            usage
            exit 0
            ;;
        *)
            GAME_DIR="$1"
            shift
            ;;
    esac
done

is_valid_game_dir() {
    [ -n "$1" ] && [ -f "$1/$GAME_EXE" ] && [ -f "$1/$PCK_FILE" ]
}

detect_game_dir() {
    if is_valid_game_dir "$GAME_DIR"; then
        printf "%s\n" "$GAME_DIR"
        return 0
    fi
    for folder in "Defilade"; do
        for base in \
            "$HOME/.local/share/Steam/steamapps/common" \
            "$HOME/.steam/steam/steamapps/common" \
            "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/common" \
            "/run/media/mmcblk0p1/steamapps/common"
        do
            cand="$base/$folder"
            if is_valid_game_dir "$cand"; then
                printf "%s\n" "$cand"
                return 0
            fi
        done
    done
    for vdf in \
        "$HOME/.local/share/Steam/steamapps/libraryfolders.vdf" \
        "$HOME/.steam/steam/steamapps/libraryfolders.vdf" \
        "$HOME/.var/app/com.valvesoftware.Steam/.local/share/Steam/steamapps/libraryfolders.vdf"
    do
        if [ -f "$vdf" ]; then
            paths="$(grep '"path"' "$vdf" 2>/dev/null | sed -E 's/.*"path"[[:space:]]+"([^"]+)".*/\1/' || true)"
            for lib in $paths; do
                for folder in "Defilade"; do
                    cand="$lib/steamapps/common/$folder"
                    if is_valid_game_dir "$cand"; then
                        printf "%s\n" "$cand"
                        return 0
                    fi
                done
            done
        fi
    done
    if is_valid_game_dir "$SCRIPT_DIR"; then
        printf "%s\n" "$SCRIPT_DIR"
        return 0
    fi
    return 1
}

RESOLVED_DIR="$(detect_game_dir || true)"
if ! is_valid_game_dir "$RESOLVED_DIR"; then
    echo "Ошибка: папка игры Defilade не найдена. Укажите путь аргументом: sh install-steamdeck.sh \"/путь/к/Defilade\"" >&2
    exit 1
fi

PYTHON_BIN=""
for p in python3 python; do
    if command -v "$p" >/dev/null 2>&1; then
        PYTHON_BIN="$p"
        break
    fi
done
if [ -z "$PYTHON_BIN" ]; then
    echo "Ошибка: требуется python3 (предустановлен на SteamOS и большинстве Linux)." >&2
    exit 1
fi

"$PYTHON_BIN" - "$MODE" "$RESOLVED_DIR" "$PAYLOAD_DIR" "$SENTRY_DLL" "$SENTRY_ORIG" "$BACKUP_DIR" "$STATE_FILE" <<'PY'
import hashlib
import json
import os
import shutil
import sys
from pathlib import Path

_, mode, game_dir_s, payload_dir_s, sentry_name, sentry_orig_name, backup_name, state_name = sys.argv
game_dir = Path(game_dir_s)
payload_dir = Path(payload_dir_s)
backup_dir = game_dir / backup_name
state_path = backup_dir / state_name
override_path = game_dir / "override.cfg"
live_dll = game_dir / sentry_name
orig_dll = game_dir / sentry_orig_name
autoload_key = "NeoLocRu"
autoload_line = 'NeoLocRu="*res://neoru_loc/ru_patch.gd"'
marker = b"[neoru_loader]"


def atomic_write(dst: Path, data: bytes) -> None:
    dst.parent.mkdir(parents=True, exist_ok=True)
    tmp = dst.with_name(dst.name + ".neoru_tmp")
    tmp.write_bytes(data)
    tmp.replace(dst)


def merge_override(path: Path) -> None:
    lines = path.read_text(encoding="utf-8-sig").splitlines() if path.is_file() else []
    out = []
    in_auto = False
    saw_auto = False
    wrote = False
    for line in lines:
        t = line.strip()
        if t.startswith("[") and t.endswith("]"):
            if in_auto and not wrote:
                out.append(autoload_line)
                wrote = True
            in_auto = t == "[autoload]"
            if in_auto:
                saw_auto = True
            out.append(line)
            continue
        if in_auto and t.startswith(autoload_key) and "=" in t and t.split("=", 1)[0].strip() == autoload_key:
            if not wrote:
                out.append(autoload_line)
                wrote = True
            continue
        out.append(line)
    if in_auto and not wrote:
        out.append(autoload_line)
    if not saw_auto:
        if out and out[-1].strip():
            out.append("")
        out.extend(["[autoload]", "", autoload_line])
    atomic_write(path, ("\n".join(out).rstrip("\n") + "\n").encode("utf-8"))


def remove_from_override(path: Path) -> bool:
    if not path.is_file():
        return False
    lines = path.read_text(encoding="utf-8-sig").splitlines()
    out = []
    in_auto = False
    remaining_auto = 0
    other_lines = 0
    for line in lines:
        t = line.strip()
        if t.startswith("[") and t.endswith("]"):
            in_auto = t == "[autoload]"
            if not in_auto:
                other_lines += 1
            out.append(line)
            continue
        if in_auto and "=" in t and t.split("=", 1)[0].strip() == autoload_key:
            continue
        if in_auto and t and not t.startswith((";", "#")):
            remaining_auto += 1
        elif not in_auto and t:
            other_lines += 1
        out.append(line)
    if remaining_auto == 0 and other_lines == 0:
        path.unlink()
        return False
    atomic_write(path, ("\n".join(out).strip() + "\n").encode("utf-8"))
    return remaining_auto > 0


if mode == "install":
    src_files = payload_dir / "files" / "neoru_loc"
    dst_loc = game_dir / "neoru_loc"
    if not src_files.is_dir():
        raise SystemExit(f"Не найдены файлы локализации: {src_files}")
    if dst_loc.exists():
        shutil.rmtree(dst_loc)
    shutil.copytree(src_files, dst_loc)

    loader_src = payload_dir / "loader" / sentry_name
    loader_bytes = loader_src.read_bytes()
    prev_state = json.loads(state_path.read_text("utf-8")) if state_path.is_file() else {}
    created_orig = bool(prev_state.get("created_sentry_orig", False))
    live_bytes = live_dll.read_bytes() if live_dll.is_file() else b""
    live_is_ours = bool(live_bytes) and (marker in live_bytes)
    live_low = live_bytes.lower()
    live_is_third_party = bool(live_bytes) and not live_is_ours and any(
        sig in live_low for sig in (b"defiladese", b"defilade_se", b"libsentry_orig")
    )
    has_explicit_se = (
        (game_dir / "DefiladeSE.dll").is_file()
        or (game_dir / "mods" / "DefiladeSE").is_dir()
        or (game_dir / "mods" / "defilade_se").is_dir()
    )
    se_detected = has_explicit_se or live_is_third_party
    bak_copy = backup_dir / sentry_name
    local_bridge_dst = game_dir / "mods" / "neoru_loc_bridge"

    def cleanup_stale_bridges() -> None:
        for stale_dir in list(prev_state.get("bridge_dirs", [])) + [str(local_bridge_dst)]:
            sp = Path(stale_dir)
            if sp.exists():
                shutil.rmtree(sp)

    if se_detected and not live_is_ours:
        bridge_src = payload_dir / "loader" / "defilade_se_bridge"
        bridge_dst = local_bridge_dst
        bridge_dst.parent.mkdir(parents=True, exist_ok=True)
        if bridge_dst.exists():
            shutil.rmtree(bridge_dst)
        shutil.copytree(bridge_src, bridge_dst)
        state = {"mode": "defilade_se_bridge", "created_sentry_orig": False, "bridge_dirs": [str(bridge_dst)]}
    elif live_is_ours:
        cleanup_stale_bridges()
        atomic_write(live_dll, loader_bytes)
        merge_override(override_path)
        state = {"mode": "loader_shared", "created_sentry_orig": created_orig, "bridge_dirs": []}
    else:
        cleanup_stale_bridges()
        if live_dll.is_file():
            atomic_write(orig_dll, live_bytes)
            created_orig = True
            atomic_write(bak_copy, live_bytes)
        atomic_write(live_dll, loader_bytes)
        merge_override(override_path)
        state = {
            "mode": "loader_fresh",
            "created_sentry_orig": created_orig,
            "loader_sha256": hashlib.sha256(loader_bytes).hexdigest(),
            "bridge_dirs": [],
        }

    atomic_write(state_path, (json.dumps(state, ensure_ascii=False, indent=2) + "\n").encode("utf-8"))
    print("Готово: русификатор Defilade установлен.")
elif mode == "uninstall":
    state = json.loads(state_path.read_text("utf-8")) if state_path.is_file() else {}
    dst_loc = game_dir / "neoru_loc"
    if dst_loc.exists():
        shutil.rmtree(dst_loc)
    for bdir in state.get("bridge_dirs", []):
        bp = Path(bdir)
        if bp.exists():
            shutil.rmtree(bp)
    has_other_autoloads = remove_from_override(override_path)
    if state.get("created_sentry_orig") and state.get("mode") != "defilade_se_bridge" and not has_other_autoloads:
        src_restore = orig_dll if orig_dll.is_file() else (backup_dir / sentry_name)
        if src_restore.is_file():
            atomic_write(live_dll, src_restore.read_bytes())
            if orig_dll.is_file():
                orig_dll.unlink()
    if backup_dir.exists():
        shutil.rmtree(backup_dir)
    print("Готово: русификатор Defilade удалён, оригинальные файлы восстановлены.")
PY
