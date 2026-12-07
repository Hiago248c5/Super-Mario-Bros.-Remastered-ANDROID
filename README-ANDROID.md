# Super Mario Bros. Remastered: Android port (technical notes)

Port of SMB1R 1.1.0 (Godot 4.6.3) to Android (arm64-v8a, Android 7.0+).
You still need an original *Super Mario Bros.* (NES) ROM.

## First launch

1. Install `SMB1R-Android.apk`.
2. On the **STORAGE ACCESS** screen, tap **ALLOW** and turn on "Allow access to manage all files".
   The game restarts and creates `/storage/emulated/0/SMB1RANDROIDAPPDATA`.
   (If you choose **SKIP**, the data stays in the app's private storage. You can change this later in Settings › Android.)
3. On the ROM screen, tap **BROWSE FILES...** and pick the `.nes` file.
   You can also put the `.nes` file inside `SMB1RANDROIDAPPDATA` (or Download) and reopen the game.

## SMB1RANDROIDAPPDATA folder

Everything that lives in the game's data folder on PC lives here:

```
SMB1RANDROIDAPPDATA/
├── resource_packs/      (BaseAssets is generated from the ROM)
├── mods/                (Godot Mod Loader .zip mods)
├── custom_characters/
├── custom_levels/
├── level_packs/
├── blueprints/
├── saves/
├── screenshots/
├── marathon_recordings/
├── settings.cfg
└── baserom.nes
```

The first time the folder is used, any data already in the private storage is copied into it.

## Controls

- **Touch (NES style):** translucent D-pad, B, A, SELECT and START.
  - D-pad: move and navigate menus
  - A: jump / confirm
  - B: run / action / back
  - START: pause
  - SELECT: `ui_cancel`
  - Touching between B and A presses both.
- **Physical controller** (Bluetooth/USB): works out of the box with the same layout as on PC, and can be remapped in Settings › Controller.
  In AUTO mode the touch controls hide when you use a controller and come back when you touch the screen.
- **Android back button:** pauses during a level and goes back in menus.

### Settings › Android

| Option | Values |
|---|---|
| TOUCH CONTROLS | AUTO / ALWAYS / OFF |
| TOUCH OPACITY | 0–10 (default 5 = 50%) |
| TOUCH SIZE | SMALL / MEDIUM / LARGE |
| VIBRATION | ON / OFF |
| USE / OPEN SMB1RANDROIDAPPDATA | requests the permission or opens the folder |

## Building

1. Godot **4.6.3-stable** with the Android export templates installed.
2. Editor Settings › Export › Android: set the Java SDK (17+) and Android SDK (platform-tools + build-tools) paths.
3. Project › Export › **Android** (preset included; no Gradle; arm64-v8a only).
4. Release keystore: fill it in the preset or use the environment variables
   `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` and `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`.

```
godot --headless --path . --export-release "Android" SMB1R-Android.apk
```

## Port files

New:
- `Scripts/Android/AndroidStorage.gd`: SMB1RANDROIDAPPDATA folder, permission, migration, opening and deleting folders.
- `Scripts/Android/AndroidStorageGate.gd` + `Scenes/Android/AndroidStorageGate.tscn`: permission screen.
- `Scripts/Android/TouchControls.gd` (autoload): NES-style touch gamepad.
- `Scripts/Android/AndroidSettings.gd`: ANDROID category in the settings menu.
- `Assets/Android/*`: app icons.

Changed:
- `Global.gd` and `addons/mod_loader/internal/path.gd`: use the SMB1RANDROIDAPPDATA folder on Android.
- `addons/mod_loader/api/log.gd`: creates `user://logs` before writing (fixes a startup crash on Android, where Godot's own file logging is off and writing to a null file segfaults in release builds).
- `RomVerifier.gd`: Android file picker (`content://` URIs) and ROM lookup in the game folder / Download.
- `SettingsMenu.tscn/.gd`, `SettingsManager.gd`, `SettingsIcon.png`: ANDROID category and defaults (fullscreen, widescreen).
- `WindowChanger.gd`: always fullscreen (immersive) on Android.
- `Disclaimer.gd`: shows the permission screen on first boot.
- `RomResourceGenerator.gd`, `ResourcePackLoader.gd`, `CustomLevelList.gd`, `LevelEditor.gd`: replacements for `move_to_trash` and `shell_show_in_file_manager`, which don't exist on Android.
- `DiscordManager.gd`: Discord disabled on Android.
- `godotgif/godotgif.gdextension`: animated GIF extension not shipped on Android (only used for .gif resource pack icons).
- `addons/mod_loader/_export_plugin/export_plugin.gd`: avoids duplicate files in the APK.
- `project.godot`: TouchControls autoload, landscape, back button doesn't quit, ETC2/ASTC, log file in `Documents/SMB1R-logs`.
- `export_presets.cfg`: Android preset.

## Co-op Edition (`coop` branch)

New:
- `Scripts/Coop/Coop.gd` (autoload `Coop`): sessions (local / LAN), per-player input maps, lives, bubbles, ENet networking, LAN discovery (UDP broadcast on port 24691, game on port 24690), level following and pause sync. On LAN every device simulates every player: inputs are relayed and each owner periodically corrects its player's position / power-up; deaths, bubbles and level changes are decided by the owner or the host.
- `Scripts/Coop/CoopLobby.gd` + `Scenes/Coop/CoopLobby.tscn`: the CO-OP menu (Extras › CO-OP).
- `Scripts/Coop/CoopBubbleState.gd`: player state used while floating in a bubble.
- `Scripts/Coop/CoopLivesHUD.gd`: lives of every player on the classic and modern HUD.
- `Scripts/Coop/CoopPlayerTag.gd`: P1–P4 tag above each player.
- `Assets/Android/icon_coop_*`: launcher icon of the Co-op Edition.

Changed:
- `Player.gd`, `Climb.gd`, `Vine.gd`, `Global.gd`: per-player input names go through `Global.player_input_name()`, deaths go through `Coop.handle_player_death()`, per-player lives / game over.
- `LevelClass.gd`: re-enables `spawn_in_extra_players()` (the game's original multiplayer hook).
- `CameraHandler.gd`: players in a bubble or out of lives don't move the camera.
- `PipeArea.gd`: players out of lives don't come out of pipes.
- `KoopaTroopa.gd`, `ShellClass.gd`: shells get a fixed name (`<Koopa>_Shell`) and report kicks, stops and waking up to `Coop` (LAN enemy sync).
- `GameHUD.gd`, `LevelTransition.gd`: per-player lives.
- `TitleScreen.tscn/.gd`: CO-OP entry in Extras.
- `GameOver.gd`, `SaveManager.gd`: reset co-op lives.
- `SettingsManager.gd`: ignores unknown sections in `settings.cfg`.
- `TouchControls.gd`: P2–P4 controllers don't hide P1's touch controls.
- `addons/mod_loader/_export_plugin/export_plugin.gd`: scripts with `@rpc` are not rewritten by the mod hook pre-processor (it would break the RPCs).
- `export_presets.cfg`: "Android Co-op" preset (package `com.smb1r.android.coop`, app name "SMB1R Co-op").

