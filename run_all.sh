#!/usr/bin/env bash
set -euo pipefail

gnome-terminal --working-directory="$PWD" -- bash -lc "./server; exec bash"
sleep 1
gnome-terminal --working-directory="$PWD" -- bash -lc "./client; exec bash"
gnome-terminal --working-directory="$PWD" -- bash -lc "./client; exec bash"
