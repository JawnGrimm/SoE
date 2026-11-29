$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$addons = Join-Path $root "addons"
$temp = Join-Path ([System.IO.Path]::GetTempPath()) ("soe-addons-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $temp | Out-Null
function Copy-Addon($source, $destination) {
    if (!(Test-Path $source)) { throw "Required addon source missing: $source" }
    if (Test-Path $destination) { Remove-Item -Recurse -Force $destination }
    Copy-Item -Recurse -Force $source $destination
}
function Download-Zip($url, $name) {
    $archive = Join-Path $temp ($name + ".zip")
    $extract = Join-Path $temp $name
    Invoke-WebRequest -Uri $url -OutFile $archive | Out-Null
    Expand-Archive -Path $archive -DestinationPath $extract -Force | Out-Null
    return $extract
}
function Find-Addon($folder, $relativePlugin) {
    $target = $relativePlugin.Replace("/", "\")
    $found = Get-ChildItem -Path $folder -Recurse -File -Filter "plugin.cfg" |
        Where-Object { $_.FullName.EndsWith($target, [StringComparison]::OrdinalIgnoreCase) } |
        Select-Object -First 1
    if (!$found) { throw "Archive missing expected addon: $relativePlugin" }
    return $found.Directory.FullName
}
try {
    git -C $root submodule update --init --recursive
    if ($LASTEXITCODE -ne 0) { throw "git submodule update failed." }
    New-Item -ItemType Directory -Path $addons -Force | Out-Null
    $staged = @("gdUnit4","godot_resource_groups","godot-sqlite","dialogue_manager","godot_state_charts","simple_cards","phantom_camera","location_graph_editor","skill_tree_kit","inventory_kit","maaacks_menus_template","maaacks_scene_loader")
    foreach ($name in $staged) {
        $path = Join-Path $addons $name
        if (Test-Path $path) { Remove-Item -Recurse -Force $path }
    }
    Copy-Addon (Join-Path $root "vendor\gdUnit4\addons\gdUnit4") (Join-Path $addons "gdUnit4")
    Copy-Addon (Join-Path $root "vendor\godot-resource-groups\addons\godot_resource_groups") (Join-Path $addons "godot_resource_groups")
    Copy-Addon (Join-Path $root "vendor\godot_dialogue_manager\addons\dialogue_manager") (Join-Path $addons "dialogue_manager")
    Copy-Addon (Join-Path $root "vendor\godot-statecharts\addons\godot_state_charts") (Join-Path $addons "godot_state_charts")
    $menusSource = Join-Path $root "vendor\maaack-menus-template\addons\maaacks_menus_template"
    Copy-Addon $menusSource (Join-Path $addons "maaacks_menus_template")
    $menus = Join-Path $addons "maaacks_menus_template"
    Remove-Item -Recurse -Force (Join-Path $menus "installer") -ErrorAction SilentlyContinue
    Remove-Item -Force (Join-Path $menus "plugin.gd"),(Join-Path $menus "plugin.gd.uid"),(Join-Path $menus "plugin.cfg") -ErrorAction SilentlyContinue
    $options = Join-Path $menus "examples\scenes\menus\options_menu\master_options_menu_with_tabs.tscn"
    if (!(Test-Path $options)) { throw "Maaack options scene missing: $options" }
    $sceneText = Get-Content $options -Raw
    $sceneText = $sceneText -replace '(script = ExtResource\("1_n7gec"\)\r?\n)', ('$1force_show_controls = true' + [Environment]::NewLine)
    Set-Content -Path $options -Value $sceneText -NoNewline
    $loaderSource = Join-Path $root "vendor\maaack-scene-loader\addons\maaacks_scene_loader"
    Copy-Addon $loaderSource (Join-Path $addons "maaacks_scene_loader")
    $loader = Join-Path $addons "maaacks_scene_loader"
    Remove-Item -Force (Join-Path $loader "plugin.gd"),(Join-Path $loader "plugin.gd.uid"),(Join-Path $loader "plugin.cfg") -ErrorAction SilentlyContinue
    $simpleCommit = "6e27f19ca64ccf2c908f45ef2bd61eba7f2895a9"
    $simpleRoot = Download-Zip "https://github.com/twdoor/simple-cards-v-2/archive/$simpleCommit.zip" "simplecards"
    Copy-Addon (Find-Addon $simpleRoot "addons/simple_cards/plugin.cfg") (Join-Path $addons "simple_cards")
    $skillCommit = "ad47763d73f6c4f0e71caa2c6bd40c5e33a8c3a2"
    $skillRoot = Download-Zip "https://github.com/BennyTheHeal/godot-skill-tree-kit/archive/$skillCommit.zip" "skilltree"
    Copy-Addon (Find-Addon $skillRoot "addons/skill_tree_kit/plugin.cfg") (Join-Path $addons "skill_tree_kit")
    Copy-Addon (Find-Addon $skillRoot "addons/inventory_kit/plugin.cfg") (Join-Path $addons "inventory_kit")
    if (!(Get-Content (Join-Path $addons "skill_tree_kit\plugin.cfg") -Raw).Contains('version="1.1.0"')) { throw "Skill Tree Kit version mismatch." }
    if (!(Get-Content (Join-Path $addons "inventory_kit\plugin.cfg") -Raw).Contains('version="1.2.0"')) { throw "Inventory Kit v1.2.0 is required." }
    $locationCommit = "70285fa1133cdd88a36fd6896893faf29eccf23d"
    $locationRoot = Download-Zip "https://github.com/PedlarGames/location-graph-editor/archive/$locationCommit.zip" "locationgraph"
    Copy-Addon (Find-Addon $locationRoot "addons/location_graph_editor/plugin.cfg") (Join-Path $addons "location_graph_editor")
    $cameraCommit = "cb6e0966ac305202c47f1d1a81c105966e29da96"
    $cameraRoot = Download-Zip "https://github.com/ramokz/phantom-camera/archive/$cameraCommit.zip" "phantomcamera"
    Copy-Addon (Find-Addon $cameraRoot "addons/phantom_camera/plugin.cfg") (Join-Path $addons "phantom_camera")
    $sqliteUrl = "https://github.com/2shady4u/godot-sqlite/releases/download/v4.9/addons.zip"
    $sqliteRoot = Download-Zip $sqliteUrl "sqlite"
    $sqliteExt = Get-ChildItem -Path $sqliteRoot -Recurse -File -Filter "gdsqlite.gdextension" | Select-Object -First 1
    if (!$sqliteExt) { throw "godot-sqlite release missing gdsqlite.gdextension." }
    $sqliteHash = (Get-FileHash (Join-Path $temp "sqlite.zip") -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sqliteHash -ne "95e91b72fe32984a84edaf6357a78753661f37a170cb362f5b948e0ede7c2cb0") { throw "godot-sqlite archive SHA256 mismatch." }
    Copy-Addon $sqliteExt.Directory.FullName (Join-Path $addons "godot-sqlite")
    if (!(Test-Path (Join-Path $addons "province_map_builder\plugin.cfg"))) { throw "Tracked Province Map Builder addon is missing." }
    if (!(Test-Path (Join-Path $addons "inventory_kit\plugin.cfg"))) { throw "Inventory Kit staging failed." }
    if (!(Test-Path (Join-Path $addons "godot-sqlite\gdsqlite.gdextension"))) { throw "SQLite extension staging failed." }
    Write-Host "All pinned addons staged. Reopen Godot and allow import to finish." -ForegroundColor Green
}
finally {
    if (Test-Path $temp) { Remove-Item -Recurse -Force $temp }
}
