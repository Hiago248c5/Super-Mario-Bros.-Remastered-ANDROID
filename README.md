# Super Mario Bros. Remastered — Android

**Port não oficial para Android do [Super Mario Bros. Remastered](https://github.com/JHDev2006/Super-Mario-Bros.-Remastered-Public)**: o remake/celebração dos jogos originais de *Super Mario Bros.*, com novas fases, modos extras, personagens customizados e editor de fases completo. Agora no seu celular, com controles touch estilo NES e suporte a controle físico.

<img width="3840" height="2160" alt="SMB1R_BANNER_printable" src="https://github.com/user-attachments/assets/ed0e97a8-614a-44e2-b69f-2654fca6196c" />

<sub>Arte por [@krystalphantasm.bsky.social](https://bsky.app/profile/krystalphantasm.bsky.social/post/3lvgmgvjeks2f)</sub>

> [!IMPORTANT]
> **É preciso ter uma ROM original de *Super Mario Bros.* (NES).** Nenhum asset original da Nintendo vem neste repositório nem no APK. O jogo gera os gráficos e sons a partir da sua ROM.
>
> Este projeto **não substitui** os jogos originais. *Super Mario Bros.* e *The Lost Levels* podem ser jogados no Nintendo Switch, pelo Nintendo Switch Online.

## 📥 Download

Baixe o `SMB1R-Android.apk` na página **[Releases](../../releases)** e instale (permita "instalar apps de fontes desconhecidas" se o Android pedir).

**Requisitos:** Android 7.0 ou mais novo, processador 64 bits (arm64-v8a) e GPU com OpenGL ES 3.0.

## ✨ O que tem de novo no Android

| | |
|---|---|
| 🎮 **Controles touch estilo NES** | D-pad, **B**, **A**, **SELECT** e **START**, semitransparentes. Tocar entre B e A aperta os dois. |
| 🔧 **Ajustes de touch** | Em *Settings › Android*: modo (AUTO / ALWAYS / OFF), **transparência** (0–10), tamanho e vibração. |
| 🕹️ **Controle físico** | Bluetooth ou USB, com o mesmo mapeamento do PC e remapeável. No modo AUTO, o touch some quando você usa o controle. |
| 📁 **Pasta `SMB1RANDROIDAPPDATA`** | Resource packs, mods, personagens, fases e saves ficam na memória interna, e não escondidos em `Android/data`. |
| 💾 **Importação da ROM** | Pelo seletor de arquivos do Android, ou deixando o `.nes` na pasta do jogo (ou em Download). |
| 📱 **Feito para celular** | Tela cheia, paisagem, widescreen por padrão e botão voltar que pausa o jogo. |

## 🚀 Primeiros passos

1. Abra o jogo e toque em **ALLOW** na tela *Storage Access*. Depois ative **"Permitir acesso para gerenciar todos os arquivos"**.
   O jogo reinicia e cria `/storage/emulated/0/SMB1RANDROIDAPPDATA`.
   *(Se preferir, toque em **SKIP** para usar o armazenamento privado do app. Dá pra mudar depois.)*
2. Na tela da ROM, toque em **BROWSE FILES...** e escolha seu `.nes`.
3. Divirta-se! 🍄

### Controles touch

| Botão | Jogo | Menus |
|---|---|---|
| D-pad | Andar / agachar / subir | Navegar |
| **A** | Pular | Confirmar |
| **B** | Correr / ação (bola de fogo) | Voltar |
| **START** | Pausar | — |
| **SELECT** | — | Cancelar |
| Voltar do Android | Pausar | Voltar |

## 📂 Pasta SMB1RANDROIDAPPDATA

```
SMB1RANDROIDAPPDATA/
├── resource_packs/       ← resource packs (BaseAssets é gerado pela ROM)
├── mods/                 ← mods .zip (Godot Mod Loader)
├── custom_characters/    ← personagens customizados
├── custom_levels/        ← fases baixadas / criadas
├── level_packs/
├── blueprints/
├── saves/
├── screenshots/
└── settings.cfg
```

Para instalar um resource pack, mod ou personagem, é só copiar para a pasta certa com qualquer gerenciador de arquivos.

## ❓ Problemas comuns

- **Removi os controles touch sem querer:** edite `SMB1RANDROIDAPPDATA/settings.cfg` e, na seção `[touch]`, troque para `mode=0`. Outra opção é conectar um controle e ir em *Settings › Android*.
- **O jogo fechou sozinho:** mande o arquivo `Documents/SMB1R-logs/godot.log` numa [issue](../../issues).
- **Ícones .gif de resource packs não aparecem:** a biblioteca de GIF animado não é incluída no Android. O resto do pack funciona normalmente.

## 🛠️ Compilando

Precisa do **Godot 4.6.3-stable** com os export templates de Android, do Java 17+ e do Android SDK. O preset **Android** já está em `export_presets.cfg` (sem Gradle, arm64-v8a):

```bash
godot --headless --path . --export-release "Android" SMB1R-Android.apk
```

Os detalhes técnicos e a lista de arquivos alterados estão em **[README-ANDROID.md](README-ANDROID.md)**.

## ❤️ Créditos

- **Super Mario Bros. Remastered:** [JHDev2006](https://github.com/JHDev2006) e todos os contribuidores do [projeto original](https://github.com/JHDev2006/Super-Mario-Bros.-Remastered-Public). Veja `credits.txt`.
- **Port para Android:** [Hiago248c5](https://github.com/Hiago248c5).
- Feito com [Godot Engine](https://godotengine.org).

*Super Mario Bros.* é marca registrada da Nintendo. Este é um projeto de fã, sem fins lucrativos e sem afiliação com a Nintendo. Distribuído sob a licença **GPL-3.0**, a mesma do projeto original (veja [LICENSE](LICENSE)).

---

<details>
<summary>🇺🇸 English</summary>

Unofficial Android port of [Super Mario Bros. Remastered](https://github.com/JHDev2006/Super-Mario-Bros.-Remastered-Public). **You still need an original SMB1 NES ROM.** Features NES-style on-screen controls with adjustable opacity/size, controller support, and an `SMB1RANDROIDAPPDATA` folder in internal storage for resource packs, mods, custom characters, levels and saves. Download the APK from [Releases](../../releases). Requires Android 7.0+, arm64.

</details>
