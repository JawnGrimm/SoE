#!/usr/bin/env bash
set -euo pipefail

repository_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
addon_root="${repository_root}/addons"
resource_groups_source="${repository_root}/vendor/godot-resource-groups/addons/godot_resource_groups"
gdunit_source="${repository_root}/vendor/gdUnit4/addons/gdUnit4"
dialogue_source="${repository_root}/vendor/godot_dialogue_manager/addons/dialogue_manager"
statecharts_source="${repository_root}/vendor/godot-statecharts/addons/godot_state_charts"
simple_cards_commit="6e27f19ca64ccf2c908f45ef2bd61eba7f2895a9"
phantom_camera_commit="cb6e0966ac305202c47f1d1a81c105966e29da96"
location_graph_commit="70285fa1133cdd88a36fd6896893faf29eccf23d"
skill_tree_kit_commit="ad47763d73f6c4f0e71caa2c6bd40c5e33a8c3a2"
province_map_source="${addon_root}/province_map_builder"
maaack_menus_source="${repository_root}/vendor/maaack-menus-template/addons/maaacks_menus_template"
maaack_scene_loader_source="${repository_root}/vendor/maaack-scene-loader/addons/maaacks_scene_loader"
sqlite_version="v4.9"
sqlite_archive_url="https://github.com/2shady4u/godot-sqlite/releases/download/${sqlite_version}/addons.zip"
sqlite_archive_sha256="95e91b72fe32984a84edaf6357a78753661f37a170cb362f5b948e0ede7c2cb0"

for required_file in \
  "${gdunit_source}/plugin.cfg" \
  "${resource_groups_source}/plugin.cfg" \
  "${dialogue_source}/plugin.cfg" \
  "${statecharts_source}/plugin.cfg" \
  "${maaack_menus_source}/base/nodes/windows/popup_window_panel.tscn" \
  "${maaack_menus_source}/examples/scenes/windows/pause_menu.tscn" \
  "${maaack_scene_loader_source}/base/nodes/autoloads/scene_loader/scene_loader.tscn" \
  "${province_map_source}/plugin.cfg"; do
  if [[ ! -f "${required_file}" ]]; then
    echo "Pinned or tracked addon source missing: ${required_file}" >&2
    echo "Initialize submodules first: git submodule update --init --recursive" >&2
    exit 1
  fi
done

mkdir -p "${addon_root}"
rm -rf "${addon_root}/gdUnit4" "${addon_root}/godot_resource_groups" "${addon_root}/godot-sqlite"
rm -rf "${addon_root}/dialogue_manager" "${addon_root}/godot_state_charts"
rm -rf "${addon_root}/simple_cards" "${addon_root}/phantom_camera" "${addon_root}/location_graph_editor"
rm -rf "${addon_root}/skill_tree_kit" "${addon_root}/inventory_kit"
rm -rf "${addon_root}/maaacks_menus_template" "${addon_root}/maaacks_scene_loader"
cp -a "${gdunit_source}" "${addon_root}/gdUnit4"
cp -a "${resource_groups_source}" "${addon_root}/godot_resource_groups"
cp -a "${dialogue_source}" "${addon_root}/dialogue_manager"
cp -a "${statecharts_source}" "${addon_root}/godot_state_charts"
# Maaack runtime scenes/scripts are consumed directly. Remove the editor plugin and installer,
# whose _enter_tree() setup wizard is interactive and not headless-safe.
cp -a "${maaack_menus_source}" "${addon_root}/maaacks_menus_template"
rm -rf "${addon_root}/maaacks_menus_template/installer"
rm -f "${addon_root}/maaacks_menus_template/plugin.gd" \
  "${addon_root}/maaacks_menus_template/plugin.gd.uid" \
  "${addon_root}/maaacks_menus_template/plugin.cfg"
# Keep the Controls tab visible even before SoE adds custom InputMap actions.
master_options_scene="${addon_root}/maaacks_menus_template/examples/scenes/menus/options_menu/master_options_menu_with_tabs.tscn"
sed -i '/script = ExtResource("1_n7gec")/a force_show_controls = true' "${master_options_scene}"
# Scene Loader runtime is used as an autoload; its editor plugin is not needed.
cp -a "${maaack_scene_loader_source}" "${addon_root}/maaacks_scene_loader"

# These upstream scenes contain script UIDs that do not match the staged scripts.
# Resolve these two script references by their stable resource paths; Godot can
# regenerate valid UIDs when the staged addon is imported in the editor.
sed -i -E '/path="res:\/\/addons\/dialogue_manager\/test_scene\.gd"/s/ uid="[^"]+"//' \
  "${addon_root}/dialogue_manager/test_scene.tscn"
sed -i -E '/path="res:\/\/addons\/maaacks_scene_loader\/base\/nodes\/autoloads\/scene_loader\/scene_loader\.gd"/s/ uid="[^"]+"//' \
  "${addon_root}/maaacks_scene_loader/base/nodes/autoloads/scene_loader/scene_loader.tscn"
rm -f "${addon_root}/maaacks_scene_loader/plugin.gd" \
  "${addon_root}/maaacks_scene_loader/plugin.gd.uid" \
  "${addon_root}/maaacks_scene_loader/plugin.cfg"

temp_dir="$(mktemp -d)"
trap 'rm -rf "${temp_dir}"' EXIT
archive_path="${temp_dir}/godot-sqlite-${sqlite_version}-addons.zip"
simple_cards_archive="${temp_dir}/simple-cards-${simple_cards_commit}.zip"
phantom_camera_archive="${temp_dir}/phantom-camera-${phantom_camera_commit}.zip"
location_graph_archive="${temp_dir}/location-graph-${location_graph_commit}.zip"
skill_tree_kit_archive="${temp_dir}/skill-tree-kit-${skill_tree_kit_commit}.zip"

echo "Downloading SimpleCards v2.14 at ${simple_cards_commit}..."
curl --fail --location --retry 3 --output "${simple_cards_archive}" \
  "https://github.com/twdoor/simple-cards-v-2/archive/${simple_cards_commit}.zip"
unzip -q "${simple_cards_archive}" -d "${temp_dir}/simple-cards"
simple_cards_source="$(find "${temp_dir}/simple-cards" -type f -path '*/addons/simple_cards/plugin.cfg' -print -quit)"
if [[ -z "${simple_cards_source}" ]]; then
  echo "Pinned SimpleCards archive did not contain addons/simple_cards/plugin.cfg." >&2
  exit 1
fi
simple_cards_source="$(dirname "${simple_cards_source}")"
grep -q 'version="2.14"' "${simple_cards_source}/plugin.cfg" || {
  echo "SimpleCards archive version does not match the v2.14 pin." >&2
  exit 1
}
cp -a "${simple_cards_source}" "${addon_root}/simple_cards"

echo "Downloading Skill Tree Kit + bundled Inventory Kit at ${skill_tree_kit_commit}..."
curl --fail --location --retry 3 --output "${skill_tree_kit_archive}" \
  "https://github.com/BennyTheHeal/godot-skill-tree-kit/archive/${skill_tree_kit_commit}.zip"
unzip -q "${skill_tree_kit_archive}" -d "${temp_dir}/skill-tree-kit"
skill_tree_source="$(find "${temp_dir}/skill-tree-kit" -type f -path '*/addons/skill_tree_kit/plugin.cfg' -print -quit)"
inventory_kit_source="$(find "${temp_dir}/skill-tree-kit" -type f -path '*/addons/inventory_kit/plugin.cfg' -print -quit)"
if [[ -z "${skill_tree_source}" || -z "${inventory_kit_source}" ]]; then
  echo "Pinned Skill Tree Kit archive must contain both addon plugin.cfg files." >&2
  exit 1
fi
skill_tree_source="$(dirname "${skill_tree_source}")"
inventory_kit_source="$(dirname "${inventory_kit_source}")"
grep -q 'version="1.1.0"' "${skill_tree_source}/plugin.cfg" || {
  echo "Skill Tree Kit archive version does not match v1.1.0." >&2
  exit 1
}
grep -q 'version="1.2.0"' "${inventory_kit_source}/plugin.cfg" || {
  echo "Bundled Inventory Kit archive version does not match v1.2.0." >&2
  exit 1
}
cp -a "${skill_tree_source}" "${addon_root}/skill_tree_kit"
cp -a "${inventory_kit_source}" "${addon_root}/inventory_kit"

echo "Downloading Location Graph Editor v1.0.3 at ${location_graph_commit}..."
curl --fail --location --retry 3 --output "${location_graph_archive}" \
  "https://github.com/PedlarGames/location-graph-editor/archive/${location_graph_commit}.zip"
unzip -q "${location_graph_archive}" -d "${temp_dir}/location-graph"
location_graph_source="$(find "${temp_dir}/location-graph" -type f -path '*/addons/location_graph_editor/plugin.cfg' -print -quit)"
if [[ -z "${location_graph_source}" ]]; then
  echo "Pinned Location Graph Editor archive did not contain addons/location_graph_editor/plugin.cfg." >&2
  exit 1
fi
location_graph_source="$(dirname "${location_graph_source}")"
grep -q 'version="1.0.3"' "${location_graph_source}/plugin.cfg" || {
  echo "Location Graph Editor archive version does not match v1.0.3." >&2
  exit 1
}
cp -a "${location_graph_source}" "${addon_root}/location_graph_editor"

echo "Downloading Phantom Camera v0.11.0.3 at ${phantom_camera_commit}..."
curl --fail --location --retry 3 --output "${phantom_camera_archive}" \
  "https://github.com/ramokz/phantom-camera/archive/${phantom_camera_commit}.zip"
unzip -q "${phantom_camera_archive}" -d "${temp_dir}/phantom-camera"
phantom_camera_source="$(find "${temp_dir}/phantom-camera" -type f -path '*/addons/phantom_camera/plugin.cfg' -print -quit)"
if [[ -z "${phantom_camera_source}" ]]; then
  echo "Pinned Phantom Camera archive did not contain addons/phantom_camera/plugin.cfg." >&2
  exit 1
fi
phantom_camera_source="$(dirname "${phantom_camera_source}")"
grep -q 'version="0.11.0.3"' "${phantom_camera_source}/plugin.cfg" || {
  echo "Phantom Camera archive version does not match the v0.11.0.3 pin." >&2
  exit 1
}
cp -a "${phantom_camera_source}" "${addon_root}/phantom_camera"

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

if [[ ! -f "${addon_root}/godot-sqlite/gdsqlite.gdextension" ]]; then
  echo "godot-sqlite staging failed: gdsqlite.gdextension is missing." >&2
  exit 1
fi

if [[ ! -f "${addon_root}/gdUnit4/bin/GdUnitCmdTool.gd" ]]; then
  echo "gdUnit4 staging failed: command-line runner is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/godot_resource_groups/plugin.cfg" ]]; then
  echo "Resource Groups staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/dialogue_manager/plugin.cfg" ]]; then
  echo "Dialogue Manager staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/godot_state_charts/plugin.cfg" ]]; then
  echo "State Charts staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/simple_cards/plugin.cfg" ]]; then
  echo "SimpleCards staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/maaacks_scene_loader/base/nodes/autoloads/scene_loader/scene_loader.tscn" ]]; then
  echo "Maaack Scene Loader runtime staging failed." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/maaacks_menus_template/examples/scenes/windows/pause_menu.tscn" ]]; then
  echo "Maaack Menus Template runtime staging failed." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/location_graph_editor/plugin.cfg" ]]; then
  echo "Location Graph Editor staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/skill_tree_kit/plugin.cfg" ]]; then
  echo "Skill Tree Kit staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/inventory_kit/plugin.cfg" ]]; then
  echo "Inventory Kit staging failed: plugin.cfg is missing." >&2
  exit 1
fi
if [[ ! -f "${province_map_source}/plugin.cfg" ]]; then
  echo "Tracked Province Map Builder v0.3.1 is missing; refusing to continue." >&2
  exit 1
fi
if [[ ! -f "${addon_root}/phantom_camera/plugin.cfg" ]]; then
  echo "Phantom Camera staging failed: plugin.cfg is missing." >&2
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

echo "Staged Skill Tree Kit v1.1.0 and bundled Inventory Kit v1.2.0 at ${skill_tree_kit_commit}; gdUnit4 v6.2.3, Godot Resource Groups v0.4.2, Dialogue Manager v4.2.0, State Charts v0.22.5, SimpleCards v2.14, Phantom Camera v0.11.0.3, Maaack Menus Template v1.8.0, Maaack Scene Loader v1.8.0, and godot-sqlite ${sqlite_version}; Location Graph Editor v1.0.3 at ${location_graph_commit}; tracked Province Map Builder v0.3.1."
