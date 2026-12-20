#!/bin/bash
set -e

root="$(cd "$(dirname "$0")" && pwd)"
project="$root/godot_project"
godot="${GODOT_BIN:-}"

if [[ -z "$godot" ]]; then
    for candidate in "$root/../godot/Godot.app/Contents/MacOS/Godot" \
        /Applications/Godot.app/Contents/MacOS/Godot \
        "$HOME/Applications/Godot.app/Contents/MacOS/Godot"; do
        if [[ -x "$candidate" ]]; then
            godot="$candidate"
            break
        fi
    done
fi
godot="${godot:-godot}"
if ! command -v "$godot" >/dev/null 2>&1; then
    echo "Godot 4.8 was not found. Install Godot or set GODOT_BIN." >&2
    exit 1
fi
if [[ "${1:-}" != --editor && ! -d "$project/.godot/imported" ]]; then
    "$godot" --headless --path "$project" --import
fi
exec "$godot" --path "$project" "$@"
