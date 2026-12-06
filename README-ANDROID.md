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
