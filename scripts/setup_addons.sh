#!/usr/bin/env bash
set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
addon_root="${repository_root}/addons"
resource_groups_source="${repository_root}/vendor/godot-resource-groups/addons/godot_resource_groups"
gdunit_source="${repository_root}/vendor/gdUnit4/addons/gdUnit4"
sqlite_version="v4.9"
sqlite_archive_url="https://github.com/2shady4u/godot-sqlite/releases/download/${sqlite_version}/addons.zip"
sqlite_archive_sha256="95e91b72fe32984a84edaf6357a78753661f37a170cb362f5b948e0ede7c2cb0"

for required_file in "${gdunit_source}/plugin.cfg" "${resource_groups_source}/plugin.cfg"; do
  if [[ ! -f "${required_file}" ]]; then
    echo "Pinned addon source missing: ${required_file}" >&2
    echo "Initialize submodules first: git submodule update --init --recursive" >&2
    exit 1
  fi
done

mkdir -p "${addon_root}"
rm -rf "${addon_root}/gdUnit4" "${addon_root}/godot_resource_groups" "${addon_root}/godot-sqlite"
cp -a "${gdunit_source}" "${addon_root}/gdUnit4"
cp -a "${resource_groups_source}" "${addon_root}/godot_resource_groups"

temp_dir="$(mktemp -d)"
trap 'rm -rf "${temp_dir}"' EXIT
archive_path="${temp_dir}/godot-sqlite-${sqlite_version}-addons.zip"

echo "Downloading godot-sqlite ${sqlite_version} official release archive..."
curl --fail --location --retry 3 --output "${archive_path}" "${sqlite_archive_url}"
echo "${sqlite_archive_sha256}  ${archive_path}" | sha256sum --check --status || {
  echo "godot-sqlite archive SHA-256 mismatch; refusing to extract." >&2
  exit 1
}

unzip -q "${archive_path}" -d "${temp_dir}/sqlite"
extension_path="$(find "${temp_dir}/sqlite" -type f -name 'gdsqlite.gdextension' -print -quit)"
if [[ -z "${extension_path}" ]]; then
  echo "Pinned godot-sqlite archive did not contain gdsqlite.gdextension." >&2
  exit 1
fi
sqlite_addon_source="$(dirname "${extension_path}")"
cp -a "${sqlite_addon_source}" "${addon_root}/godot-sqlite"

if [[ ! -f "${addon_root}/gdUnit4/bin/GdUnitCmdTool.gd" ]]; then
  echo "gdUnit4 staging failed: command-line runner is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/godot_resource_groups/plugin.cfg" ]]; then
  echo "Resource Groups staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/godot-sqlite/gdsqlite.gdextension" ]]; then
  echo "godot-sqlite staging failed: extension descriptor is missing." >&2
  exit 1
fi

if [[ -f "${addon_root}/godot-sqlite/plugin.cfg" ]]; then
  echo "godot-sqlite v4.9 archive contains plugin.cfg; GDExtension remains the project integration."
else
  echo "Verified: godot-sqlite v4.9 archive has no plugin.cfg; gdsqlite.gdextension is the auto-loading integration."
fi

echo "Staged gdUnit4 v6.2.3, Godot Resource Groups v0.4.2, and godot-sqlite ${sqlite_version}."
