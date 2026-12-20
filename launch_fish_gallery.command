#!/bin/bash
set -e
root="$(cd "$(dirname "$0")" && pwd)"
exec "$root/launch_godot.sh" --script res://scripts/fish_gallery.gd
