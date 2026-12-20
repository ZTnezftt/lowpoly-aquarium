#!/bin/bash
set -e
root="$(cd "$(dirname "$0")" && pwd)"
exec "$root/launch_godot.sh" --script res://tests/tidal_foraging_preview.gd
