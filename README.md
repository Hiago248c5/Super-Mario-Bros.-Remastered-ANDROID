# Super Mario Bros. Remastered — Android (Co-op Edition)

> [!NOTE]
> This is the **optional Co-op Edition** (`coop` branch). It installs as a separate app (**SMB1R Co-op**), next to the normal version, and shares the same `SMB1RANDROIDAPPDATA` folder. The regular version lives on the [`main`](../../tree/main) branch.

**An unofficial Android port of [Super Mario Bros. Remastered](https://github.com/JHDev2006/Super-Mario-Bros.-Remastered-Public)**: a remake and celebration of the original *Super Mario Bros.* games, with new levels, custom modes, custom characters and a full level editor. Now on your phone, with NES-style touch controls and physical controller support.

<img width="3840" height="2160" alt="SMB1R_BANNER_printable" src="https://github.com/user-attachments/assets/ed0e97a8-614a-44e2-b69f-2654fca6196c" />

<sub>Art by [@krystalphantasm.bsky.social](https://bsky.app/profile/krystalphantasm.bsky.social/post/3lvgmgvjeks2f)</sub>

> [!IMPORTANT]
> **You need an original *Super Mario Bros.* (NES) ROM to play.** Neither this repository nor the APK contains any original Nintendo assets. The game builds its graphics and sounds from your own ROM.
>
> This project is **not** a replacement for the original games. *Super Mario Bros.* and *The Lost Levels* are available on Nintendo Switch through Nintendo Switch Online.

## 📥 Download

Grab `SMB1R-Android-Coop.apk` (Co-op Edition) or `SMB1R-Android.apk` (normal version) from the **[Releases](../../releases)** page and install it. Allow "install unknown apps" if Android asks.

**Requirements:** Android 7.0 or newer, a 64-bit (arm64-v8a) device and a GPU with OpenGL ES 3.0.

## 🤝 Co-op (Extras › CO-OP)

Play with **up to 4 players**, on one device or on up to 4 phones on the same Wi-Fi.

| Mode | How it works |
|---|---|
| 🎮 **Local co-op** | Everyone plays on the same device. P1 uses the touch controls / keyboard (or a controller after pressing START on it); P2–P4 press **A** on their controller to join. Left / right picks the character. |
| 📶 **LAN co-op** | One phone taps **HOST LAN GAME**; the others tap **JOIN LAN GAME** and pick it from the list (or type the host's IP, shown on its screen). Each phone controls its own player. |

- 🫧 **Bubbles:** if you die while another player is still alive, you come back **inside a bubble** that floats to the nearest player. Touch them (or press jump next to them) to pop it.
- ❤️ **Lives for each player**, shown on both the **classic** and the **modern** HUD and on the world screen. Extra lives (1-UPs, 100 coins…) go to everyone.
- 💀 Out of lives? You sit out the rest of the level and come back in the next one with 1 life. **Game over** only when everybody is out of lives.
- On LAN the enemies are synced between phones: defeated enemies, shells (stomped, kicked, stopped, waking up), despawns, and the position of the enemies around the players (the host is the reference).
- Co-op works in the story campaigns (and custom levels in local co-op). After setting up the players, start a game from **PLAY GAME** as usual; on LAN the other phones follow the host into every level.

> [!TIP]
> If **JOIN LAN GAME** doesn't find the host, type the IP shown on the host's screen. Some routers and phones block the automatic search.

## ✨ What's new on Android

| | |
|---|---|
| 🎮 **NES-style touch controls** | Translucent D-pad, **B**, **A**, **SELECT** and **START**. Touch between B and A to press both. |
| 🔧 **Touch settings** | Under *Settings › Android*: mode (AUTO / ALWAYS / OFF), **opacity** (0–10), size and vibration. |
| 🕹️ **Controller support** | Bluetooth or USB, using the same remappable layout as on PC. In AUTO mode the touch controls hide while you use a controller. |
| 📁 **`SMB1RANDROIDAPPDATA` folder** | Resource packs, mods, custom characters, levels and saves live in internal storage, not hidden away in `Android/data`. |
| 💾 **ROM import** | Pick it with the Android file picker, or drop the `.nes` file in the game folder (or Download). |
| 📱 **Built for phones** | Fullscreen, landscape, widescreen by default, and the back button pauses the game. |

## 🚀 Getting started

1. Open the game and tap **ALLOW** on the *Storage Access* screen, then turn on **"Allow access to manage all files"**.
   The game restarts and creates `/storage/emulated/0/SMB1RANDROIDAPPDATA`.
   *(Tap **SKIP** instead to keep the data in the app's private storage. You can change this later.)*
2. On the ROM screen, tap **BROWSE FILES...** and pick your `.nes` file.
3. Have fun! 🍄

### Touch controls

| Button | In game | In menus |
|---|---|---|
| D-pad | Move / crouch / climb | Navigate |
| **A** | Jump | Confirm |
| **B** | Run / action (fireball) | Back |
| **START** | Pause | — |
| **SELECT** | — | Cancel |
| Android back button | Pause | Back |

### Level editor on touch

The editor has its own touch toolbar in the top-right corner:

| Button | What it does |
|---|---|
| **ITEMS** / **CLOSE** | Open / close the items menu (the `E` key on PC) |
| **PLAY** / **STOP** | Playtest the level / go back to editing |
| **DRAW** | Place the selected item (tap or drag) |
| **ERASE** | Remove items (tap or drag) |
| **FILL** | Drag a rectangle to fill it with the selected item |
| **MOVE** | Drag to move the camera around the level |
| **EDIT** | Tap an item to open its properties |
| **PICK** | Tap an item to select it (eyedropper) |
| **UNDO** / **REDO** | Undo / redo |
| **LAYER** | Switch to the next layer |

Items with a **+** in the items menu have variants (for example mushroom → poison mushroom → 1UP). **Hold** the item to switch between its variants, then tap it to pick it. On PC you hover it and use the mouse wheel.

When a properties panel is open (EDIT tool), the **CLOSE** button closes it.

### Update check

The title screen checks the [releases of this repository](https://github.com/Hiago248c5/Super-Mario-Bros.-Remastered-ANDROID/releases) and shows **LATEST** or **OUTDATED** in the bottom-left corner. When it says OUTDATED, tap it to open the releases page. The normal and co-op editions are checked separately (co-op tags contain `coop`).

## 🌐 Online mods (GameBanana)

From the title screen, go to **Extras → ONLINE MODS** to browse, search and download mods straight from [GameBanana](https://gamebanana.com/games/22798) without leaving the app.

- Filter by **ALL / PACKS / CHARS / LEVELS** (resource packs, custom characters, custom levels).
- Type in the search box and press **GO** to find a mod by name or author (searches the newest mods).
- Tap **GET** on a mod to download and install it automatically into the right folder (`resource_packs/`, `custom_characters/` or `level_packs/`). It then shows up in the game's own menus.
- Only `.zip` mods install automatically; for `.rar` ones it shows **USE SITE** (download those from the website).

## 📂 The SMB1RANDROIDAPPDATA folder

```
SMB1RANDROIDAPPDATA/
├── resource_packs/       ← resource packs (BaseAssets is generated from the ROM)
├── mods/                 ← .zip mods (Godot Mod Loader)
├── custom_characters/    ← custom characters
├── custom_levels/        ← downloaded / created levels
├── level_packs/
├── blueprints/
├── saves/
├── screenshots/
└── settings.cfg
```

To install a resource pack, mod or character, copy it into the matching folder with any file manager.

## ❓ Troubleshooting

- **I turned the touch controls off by accident:** open `SMB1RANDROIDAPPDATA/settings.cfg` and set `mode=0` in the `[touch]` section. You can also connect a controller and go to *Settings › Android*.
- **The game closed by itself:** attach `Documents/SMB1R-Coop-logs/godot.log` (Co-op Edition) or `Documents/SMB1R-logs/godot.log` (normal version) to an [issue](../../issues).
- **Animated .gif resource pack icons don't show:** the animated GIF library isn't shipped on Android. Everything else in the pack still works.

## 🛠️ Building

You need **Godot 4.6.3-stable** with the Android export templates, Java 17+ and the Android SDK. The **Android** preset is already in `export_presets.cfg` (no Gradle, arm64-v8a):

```bash
godot --headless --path . --export-release "Android Co-op" SMB1R-Android-Coop.apk
```

Technical details and the full list of changed files are in **[README-ANDROID.md](README-ANDROID.md)**.

## ❤️ Credits

- **Super Mario Bros. Remastered:** [JHDev2006](https://github.com/JHDev2006) and all contributors of the [original project](https://github.com/JHDev2006/Super-Mario-Bros.-Remastered-Public). See `credits.txt`.
- **Android port:** [Hiago248c5](https://github.com/Hiago248c5).
- Made with [Godot Engine](https://godotengine.org).

*Super Mario Bros.* is a trademark of Nintendo. This is a non-profit fan project with no affiliation with Nintendo. Licensed under **GPL-3.0**, like the original project (see [LICENSE](LICENSE)).
