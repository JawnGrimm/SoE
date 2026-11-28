#!/usr/bin/env bash
set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source_addon="${repository_root}/vendor/gdUnit4/addons/gdUnit4"
target_addon="${repository_root}/addons/gdUnit4"

if [[ ! -f "${source_addon}/plugin.cfg" ]]; then
  echo "Pinned gdUnit4 addon not found. Initialize submodules first:" >&2
  echo "  git submodule update --init --recursive" >&2
  exit 1
fi

mkdir -p "${repository_root}/addons"
rm -rf "${target_addon}"
cp -a "${source_addon}" "${target_addon}"

if [[ ! -f "${target_addon}/bin/GdUnitCmdTool.gd" ]]; then
  echo "gdUnit4 staging failed: command-line runner is missing." >&2
  exit 1
fi

echo "Staged pinned gdUnit4 v6.2.3 at addons/gdUnit4."
