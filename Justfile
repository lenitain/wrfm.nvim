default: check

# Format the Lua sources and tests.
format:
	stylua .

# Check formatting without changing files.
lint:
	stylua --check .

# Run the test suite against the nvim in PATH, or NVIM=...
test:
	${NVIM:-nvim} --headless -u NONE -l tests/run.lua

# Regenerate tests/fixtures/golden/*.txt from the installed `wrfm` CLI.
golden:
	#!/usr/bin/env bash
	set -euo pipefail
	command -v wrfm >/dev/null 2>&1 || { echo "error: wrfm CLI not found in PATH" >&2; exit 1; }
	version="$(wrfm --version 2>/dev/null || echo unknown)"
	golden=tests/fixtures/golden
	mkdir -p "$golden"
	rm -f "$golden"/*.txt
	for model_path in tests/fixtures/models/*.wrfm; do
	  model="$(basename "$model_path" .wrfm)"
	  for view in "30 45" "0 0" "90 0"; do
	    read -r pitch yaw <<<"$view"
	    for size in 40x12 17x7; do
	      w="${size%x*}"
	      h="${size#*x}"
	      out="$golden/$model-$pitch-$yaw-$size.txt"
	      {
	        echo "# wrfm render $model_path --format braille --views= --pitch=$pitch --yaw=$yaw --width=$w --height=$h"
	        echo "# generated-with: $version"
	        wrfm render "$model_path" --format braille --views= \
	          --pitch="$pitch" --yaw="$yaw" --width="$w" --height="$h" \
	          | grep -v '^#' | sed 's/[[:space:]]*$//' | head -n "$h"
	      } > "$out"
	      echo "wrote $out"
	    done
	  done
	done

check: lint test
