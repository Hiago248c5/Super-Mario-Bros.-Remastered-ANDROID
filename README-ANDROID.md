# Super Mario Bros. Remastered: port para Android

Port do SMB1R 1.1.0 (Godot 4.6.3) para Android (arm64-v8a, Android 7.0+).
Você continua precisando da ROM original do *Super Mario Bros.* (NES).

## Primeira execução

1. Instale `SMB1R-Android.apk`.
2. Na tela **STORAGE ACCESS**, toque em **ALLOW** e ative "Permitir acesso para gerenciar todos os arquivos".
   O jogo reinicia e cria a pasta `/storage/emulated/0/SMB1RANDROIDAPPDATA`.
   (Se escolher **SKIP**, os dados ficam no armazenamento privado do app. Dá pra mudar depois em Settings › Android.)
3. Na tela de verificação da ROM, toque em **BROWSE FILES...** e escolha o `.nes`.
   Outra opção é colocar o `.nes` dentro de `SMB1RANDROIDAPPDATA` (ou em Download) e reabrir o jogo.

## Pasta SMB1RANDROIDAPPDATA

Tudo que no PC fica na pasta de dados do jogo fica aqui:

```
SMB1RANDROIDAPPDATA/
├── resource_packs/      (BaseAssets é gerado a partir da ROM)
├── mods/                (mods .zip do Godot Mod Loader)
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

Na primeira vez que a pasta é usada, os dados que já estavam no armazenamento privado são copiados pra ela.

## Controles

- **Touch (estilo NES):** D-pad, B, A, SELECT e START, semitransparentes.
  - D-pad: andar e navegar nos menus
  - A: pular / confirmar
  - B: correr / ação / voltar
  - START: pausar
  - SELECT: `ui_cancel`
  - Tocar entre B e A aperta os dois juntos.
- **Controle físico** (Bluetooth/USB): funciona direto, com o mesmo mapeamento do PC, e pode ser remapeado em Settings › Controller.
  No modo AUTO, os controles touch somem quando você usa um controle e voltam quando você toca na tela.
- **Botão voltar do Android:** pausa durante a fase e volta nos menus.

### Settings › Android

| Opção | Valores |
|---|---|
| TOUCH CONTROLS | AUTO / ALWAYS / OFF |
| TOUCH OPACITY | 0–10 (padrão 5 = 50%) |
| TOUCH SIZE | SMALL / MEDIUM / LARGE |
| VIBRATION | ON / OFF |
| USE / OPEN SMB1RANDROIDAPPDATA | pede a permissão ou abre a pasta |

## Compilar

1. Godot **4.6.3-stable** com os export templates de Android instalados.
2. Editor Settings › Export › Android: caminho do Java SDK (17+) e do Android SDK (platform-tools + build-tools).
3. Project › Export › **Android** (preset já incluído; sem Gradle; só arm64-v8a, porque o `godotgif` só tem binário arm64 pra Android).
4. Release keystore: preencha no preset ou use as variáveis de ambiente
   `GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `GODOT_ANDROID_KEYSTORE_RELEASE_USER` e `GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD`.

```
godot --headless --path . --export-release "Android" SMB1R-Android.apk
```

## Arquivos do port

Novos:
- `Scripts/Android/AndroidStorage.gd`: pasta SMB1RANDROIDAPPDATA, permissão, migração, abrir pasta, apagar pasta.
- `Scripts/Android/AndroidStorageGate.gd` + `Scenes/Android/AndroidStorageGate.tscn`: tela de permissão.
- `Scripts/Android/TouchControls.gd` (autoload): gamepad touch estilo NES.
- `Scripts/Android/AndroidSettings.gd`: categoria ANDROID nas configurações.
- `Assets/Android/*`: ícones do app.

Alterados:
- `Global.gd` e `addons/mod_loader/internal/path.gd`: usam a pasta SMB1RANDROIDAPPDATA no Android.
- `RomVerifier.gd`: seletor nativo do Android (URIs `content://`) e busca da ROM na pasta/Download.
- `SettingsMenu.tscn/.gd`, `SettingsManager.gd`, `SettingsIcon.png`: categoria ANDROID e padrões (tela cheia, widescreen).
- `WindowChanger.gd`: sempre tela cheia (imersivo) no Android.
- `Disclaimer.gd`: mostra a tela de permissão no primeiro boot.
- `RomResourceGenerator.gd`, `ResourcePackLoader.gd`, `CustomLevelList.gd`, `LevelEditor.gd`: substitutos para `move_to_trash` e `shell_show_in_file_manager`, que não existem no Android.
- `DiscordManager.gd`: Discord desligado no Android.
- `addons/mod_loader/_export_plugin/export_plugin.gd`: evita arquivos duplicados no APK.
- `project.godot`: autoload TouchControls, paisagem, botão voltar não fecha o jogo, ETC2/ASTC.
- `export_presets.cfg`: preset Android.
