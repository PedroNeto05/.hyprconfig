# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Personal dotfiles for an **Arch Linux + Hyprland (Wayland)** desktop. There is no build/test/lint
suite — this repo is configuration plus shell/Python installer scripts. Comments, notifications, and
log messages are written in **Portuguese (pt-BR)**; keep that language when editing them.

## Stow layout (the core convention)

Dotfiles are deployed with **GNU Stow**, not copied. Each top-level directory (`hypr`, `dms`,
`rofi`, `themes`, `scripts`, `systemd-daemons`, `nautilus-scripts`, etc.) is a *stow package* whose
internal tree mirrors `$HOME`. For example `hypr/.config/hypr/hyprland.lua` is symlinked to
`~/.config/hypr/hyprland.lua`. When adding a new config file, place it at the real path it should
occupy under `$HOME`, prefixed by its package directory.

The list of packages that actually get stowed lives in `PACKAGES` inside
`modules/pre/02_environment.sh` — a new top-level package dir is ignored until added there.

## Installation flow

Two entrypoints, run in order; both resolve their own dir into `$DOTFILES_DIR`/`$SCRIPT_DIR` and
`source` modules that define functions:

- `./pre.sh` → `modules/pre/01_dependencies.sh` (pacman essentials + bootstraps `yay`) then
  `modules/pre/02_environment.sh` (stows packages, installs rofi fonts, clones `~/.dotfiles` and
  runs its `stow.sh`, conditionally runs `03_btrfs.sh` if `snapper` is present, installs tmux TPM).
- `./install.sh [--gaming] [--plymouth] [--cpu V] [--gpu V]` → `modules/install/00_hardware.sh`
  (CPU/GPU/chassis detection) → `modules/install/01_packages.sh` (`install_main_packages`)
  then `modules/post/01_system_config.sh` (`configure_post_installation`), which invokes
  `modules/post/03_laptop.sh` (`configure_laptop`), `modules/post/04_dms.sh` (`configure_dms`) and
  finally `modules/post/02_daemons.sh`.

Notes:
- Package lists in `01_packages.sh` are grouped bash arrays (`PKG_*`); flags and detected tooling
  (snapper/grub) append extra packages conditionally. Everything is installed via `yay`.
- `00_hardware.sh` also exports `IS_LAPTOP` / `HAS_HYBRID_GPU` via `collect_laptop_packages`
  (battery in `/sys/class/power_supply/BAT*`, `hostnamectl chassis`, DMI `chassis_type`). This
  gates both directions: `PKG_LAPTOP` + `LAPTOP_PACKAGES` are added on laptops, while
  `PKG_GPU_TUNING_AMD` (corectrl, radeontop) and `gamescope-session-cachyos` are desktop-only.
  There is deliberately **no `--notebook` flag** — detection is automatic.
- `02_daemons.sh` enables every `*.service`/`*.timer` in `~/.config/systemd/user` (so the daemon
  must be stowed there first — see `systemd-daemons/`).
- README references `./pre-install.sh`, but the actual file is `./pre.sh`.

## Hyprland config

Hyprland 0.55+ uses **Lua** config (hyprlang `.conf` is deprecated and will be dropped).
`hypr/.config/hypr/hyprland.lua` is only a dispatcher that `require`s topic modules in the same dir
(`monitor`, `autostart`, `environment`, `permissions`, `look_and_feel`, `input`, `keybinds`,
`windows_and_workspaces`, and last `laptop`). Edit the relevant topic file, not the dispatcher. The
config dir is already on Lua's `package.path`, so `require("input")` loads `input.lua`.

- Lua `local`s are file-scoped (unlike hyprlang `$vars`, which leaked across `source`d files), so
  shared values live in `programs.lua`, which returns a table: `local programs = require("programs")`
  then `programs.mainMod`, `programs.terminal`, etc.
- Mouse binds (the old `bindm`) need `{ mouse = true }`; `bindl`/`bindel` map to
  `{ locked = true }` / `{ locked = true, repeating = true }`.
- `hyprsunset.conf` is **not** a Hyprland config: hyprsunset still reads hyprlang, so it stays
  `.conf`.
- `laptop.lua` is always loaded on every machine — on a desktop none of its rules match a real
  device (no `Lid Switch`, no `XF86Kbd*` keys), so it needs no conditional require.
- Validate with `Hyprland --verify-config -c <checkout>/hypr/.config/hypr/hyprland.lua`; it works on
  any checkout without restarting the session. `~/.config/hypr` is a folded stow symlink to
  `~/.hyprconfig/hypr/.config/hypr`, so edits in that checkout are live, but Hyprland picks `.lua`
  vs `.conf` only at startup.

## Desktop shell (DankMaterialShell)

The UI layer is **DankMaterialShell 1.5** (`dms-shell` + `quickshell` from Arch `extra`), started by
`dms run` in `autostart.lua`. It replaces waybar, dunst, hypridle, hyprlock, hyprpaper, cliphist and
polkit-gnome — don't reintroduce those. UI keybinds call `dms ipc call <target> <method>`; method
names change between releases, so check the **1.5** docs (`danklinux.com/docs/1.5/...`), not latest.

- `settings.json` and `session.json` are written by the DMS GUI, so they are **not stowed**:
  `modules/post/04_dms.sh` copies `modules/post/assets/dms-settings.json` and seeds the wallpaper
  only when the files don't exist yet. Idle timeouts (`ac*`/`battery*Timeout`) are in **seconds**.
- The `dms` stow package holds only plugins, which DMS reads but never writes.
  `02_environment.sh` pre-creates `~/.config/DankMaterialShell/plugins` so stow links just the plugin
  dir instead of folding the whole config dir into the repo.
- `DMS_DISABLE_MATUGEN=1` (`environment.lua`) keeps the static Tokyo Night GTK/Qt theme from `themes`.
- Still outside DMS: screenshot (rofi + grim/slurp/swappy, with `hyprpicker -r -z` freezing the
  screen — DMS screenshots are niri-only), hyprsunset (3 time-based steps), keyboard backlight, and
  the lid / monitor-guard scripts.

## Nautilus custom scripts (Python)

A single Nautilus extension, `nautilus-scripts/.local/share/nautilus-python/extensions/dynamic_context_menu.py`,
builds a right-click "Scripts" submenu dynamically:

- It looks in `~/.config/nautilus-custom-scripts/<ext>/` where `<ext>` is the (single, shared)
  extension of the selected files (e.g. `pdf/`, `xopp/`). Mixed extensions or directories → no menu.
- Any executable file in that folder becomes a menu entry; its filename (minus extension, `_` → space,
  title-cased) is the label.
- Filename suffix `_single` means "single-file only" — such scripts are hidden when multiple files are
  selected. The script receives the selected file paths as `argv`.

The script project is a `uv` project (`nautilus-custom-scripts/pyproject.toml`, Python >= 3.14,
`pymupdf`); `uv sync` is run during post-install. Scripts use a **hardcoded venv shebang**
(`#!/home/pedro/.config/nautilus-custom-scripts/.venv/bin/python`) — preserve/adjust this for a
different user. They surface errors to the user via `notify-send` / `zenity`, not stdout.

## Conventions

- Module scripts define functions and are `source`d by the entrypoints, which rely on exported
  `$DOTFILES_DIR` / `$SCRIPT_DIR`; keep that pattern for new modules.
- Operations are written to be idempotent (existence checks before clone/create/append).
- `.gitignore` excludes `**/.venv/` and `**/default.target.wants/`.
