# AGENTS.md

Guidance for coding agents (Claude Code, Codex, OpenCode, Cursor, Gemini CLI, etc.) working in this
repository. This is the canonical instructions file: `CLAUDE.md` only imports it, so write new
rules here.

## What this is

Personal dotfiles for an **Arch Linux + Hyprland (Wayland)** desktop. There is no build/test/lint
suite — this repo is configuration plus shell/Python installer scripts. Comments, notifications, and
log messages are written in **Portuguese (pt-BR)**; keep that language when editing them.

## Stow layout (the core convention)

Dotfiles are deployed with **GNU Stow**, not copied. Each top-level directory (`hypr`, `waybar`,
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
  runs its `stow.sh`, conditionally runs `03_btrfs.sh` if `snapper` is present, runs
  `04_workspace_ssd.sh` (optional second-SSD "Workspace") and, with snapper, `05_snapshots.sh`
  (retention policy), then clones tmux TPM — only TPM: tmux itself arrives with `install.sh`, so
  `configure_post_installation` runs `~/.tmux/plugins/tpm/bin/install_plugins` to fetch the plugins
  listed in `~/.dotfiles/tmux/.tmux.conf` (tmux-resurrect + tmux-continuum keep sessions across
  reboots; continuum must stay listed after the theme, which rewrites `status-right`).
- `./install.sh [--gaming] [--plymouth] [--cpu V] [--gpu V]` → `modules/install/00_hardware.sh`
  (CPU/GPU/chassis detection) → `modules/install/01_packages.sh` (`install_main_packages`)
  then `modules/post/01_system_config.sh` (`configure_post_installation`), which invokes
  `modules/post/05_bluetooth.sh` (`configure_bluetooth`), `modules/post/04_voxtype.sh`
  (`configure_voxtype`), `modules/post/06_privacy.sh` (`configure_privacy`),
  `modules/post/07_battery.sh` (`configure_battery_limit`),
  `modules/post/03_laptop.sh` (`configure_laptop`) and finally `modules/post/02_daemons.sh`.

Notes:
- Package lists in `01_packages.sh` are grouped bash arrays (`PKG_*`); flags and detected tooling
  (snapper/grub) append extra packages conditionally. Everything is installed via `yay`.
- `00_hardware.sh` also exports `IS_LAPTOP` / `HAS_HYBRID_GPU` via `collect_laptop_packages`
  (battery in `/sys/class/power_supply/BAT*`, `hostnamectl chassis`, DMI `chassis_type`). This
  gates both directions: `PKG_LAPTOP` + `LAPTOP_PACKAGES` are added on laptops, while
  `PKG_GPU_TUNING_AMD` (corectrl, radeontop) and `gamescope-session-cachyos` are desktop-only.
  There is deliberately **no `--notebook` flag** — detection is automatic.
- Everything machine-dependent is gated on **detected capability, never on a model name**
  (the user asked for this: support a given laptop without special-casing it). GPU detection
  reads PCI class/vendor/device from `/sys/bus/pci/devices` (`gpu_pci_ids`); never grep `lspci`
  text (`ati` matched "Corpor**ati**on"). NVIDIA: device id >= 0x1e00 (Turing+) →
  `nvidia-open-dkms`, older → `nvidia-580xx-*` (AUR); plain `nvidia-dkms` no longer exists and
  a missing package aborts the whole `yay` run. Exports `HAS_NVIDIA`.
- Power modes: `modules/post/laptop/power-mode` → `/usr/local/bin/power-mode` (root helper,
  sudoers rule for the user, `power-mode-restore.service`, udev rule on `Mains` change). Maps
  eco/quiet/balanced/performance/turbo onto `/sys/firmware/acpi/platform_profile` + CPU EPP. The
  kernel's `platform_profile_choices` is not trusted: acer-wmi with predator_v4 advertises all 5
  without asking the firmware, but the Nitro 5 AN515-57 firmware accepts only quiet / balanced /
  balanced-performance / performance (supported bitmap 0x33 — NitroSense Quiet/Default/Extreme/
  Turbo). `power-mode probe` (on AC only — on battery the firmware refuses strong modes on purpose)
  writes each advertised profile, keeps those that read back, and stores them in
  `/var/lib/power-mode/supported`. It runs at install, and from `restore` on the first boot on AC or
  after a kernel change. `restore`/`probe` also generate `/var/lib/power-mode/menu.xml`, the
  Waybar `menu-file` (read once when the module is built, so it is generated at boot; a missing file
  or a `menu-actions` id absent from it only logs a warning). It **replaces power-profiles-daemon**
  (masked): PPD has 3 profiles and rewrites platform_profile. Waybar `custom/power-profile`
  (`scripts/power-profile.sh`) hides itself without a battery. Acer Nitro/Predator only:
  `enable_acer_gaming_profiles` writes `acer_wmi predator_v4=1` if (and only if) platform_profile
  is missing and the option makes it appear (it would override a model's own quirk otherwise). Test
  the helper against a fake sysfs by replacing its paths and overriding `write_profile` with a fake
  firmware that rejects some values.
- Hybrid GPU is handled at runtime in `hypr/environment.lua`: primary = `boot_vga` card; if it is
  not NVIDIA, `AQ_DRM_DEVICES` = primary plus every secondary card that has an external connector
  (HDMI/DP/DVI — on Acer Nitro 5 the HDMI is wired to the dGPU, and Hyprland only sees monitors of
  listed cards, so this makes hotplug work), and `VOXTYPE_GPU_ISOLATION=true`. Opt-out for battery:
  `~/.config/hypr/igpu-only` → dGPU only if a monitor is already connected on it at login. NVIDIA env vars are set only
  when NVIDIA is primary. Skipped when `AQ_DRM_DEVICES` is already set (reloads). Hyprland parses
  the config before creating the Aquamarine backend, so env set there applies.
- Privacy module (Waybar `custom/privacy`, `scripts/privacy.sh`, signal 9): click opens a static GTK
  menu (`waybar/.config/waybar/menus/privacy.xml`, ids = `menu-actions`) to block/unblock camera,
  mic or both separately; state is shown by the icons (each turns red via a pango span when blocked)
  and the tooltip, since the menu file is read once. Camera: `modules/post/privacy/camera-privacy` →
  `/usr/local/bin/camera-privacy` (root, sudoers rule from `06_privacy.sh`) unbinds the USB
  interfaces from `uvcvideo` (works while the camera is open), `rmmod`s it and writes
  `/etc/modprobe.d/camera-privacy.conf` (`install uvcvideo /bin/false`) so hotplug/boot can't reload
  it — persists across reboots. Only UVC webcams; v4l2loopback/capture cards are left alone on
  purpose. Mic: mutes every non-`.monitor` PipeWire source; the state file
  `~/.local/state/waybar/privacy-mic` (exists = blocked) lists sources that were already muted, so
  unblocking restores them; each `status` re-mutes new/unmuted sources while blocked.
- Battery charge limit: left click on the native Waybar `battery` module opens the static menu
  `menus/battery-limit.xml` (generic `menu`/`menu-actions`, Waybar >= 0.11; `format-alt` moved to
  right click via `format-alt-click`), whose actions run `scripts/battery-limit.sh on|off|status`
  (state shown by notification — no extra bar icon, user's choice). on = stop at 80%, off = 100%. Root helper
  `modules/post/battery/battery-limit` → `/usr/local/bin/battery-limit` (sudoers rule from
  `07_battery.sh`). Backends by capability: standard `BAT*/charge_control_end_threshold`, else
  `/sys/bus/wmi/drivers/acer-wmi-battery/health_mode` (AUR `acer-wmi-battery-dkms`, installed only when
  the Acer battery WMI GUID `79772EC5-04B1-4BFD-843C-61E7F77B6CC9` exists — Acer firmware only offers
  a fixed 80%). Choice persists in `/var/lib/battery-limit/enabled`; `battery-limit-restore.service`
  reapplies it at boot and after suspend/hibernate.
- Removable media (pendrive / external HD): `waybar/.config/waybar/scripts/removable-media.py`,
  started from `autostart.lua`. A Waybar `custom/*` menu can't do this: its GtkBuilder `menu-file`
  is read once when the module is built, so the items are fixed. The script is a
  tray item (libappindicator → SNI + dbusmenu, so Waybar draws the menu with `styles/menu.css`)
  listing each removable drive with "Abrir" per filesystem and "Ejetar" (unmount all, lock LUKS,
  `udisksctl power-off`). Removable = drive `ConnectionBus == usb` or `Removable`/`MediaRemovable`;
  internal SATA/NVMe never shows. Hiding: Waybar has `show-passive-items: true`, so a PASSIVE
  status would still show — instead the watcher (default mode) spawns `--tray` only while a device
  exists and the tray process exits when the last one goes, which drops the item. The icon is the
  Nerd Font glyph rendered to a PNG in `$XDG_RUNTIME_DIR/removable-media/`. Use `/usr/bin/python3`
  (asdf shadows `python` without `gi`).
- `02_daemons.sh` enables every `*.service`/`*.timer` in `~/.config/systemd/user` (so the daemon
  must be stowed there first — see `systemd-daemons/`).
- Voice dictation (`voxtype-bin`, `PKG_DICTATION`): config in the `voxtype` stow package
  (multilingual `large-v3-turbo`, `language = ["pt", "en"]`), push-to-talk on Super+D in
  `keybinds.lua`. The daemon starts via the `hyprland.start` hook in `autostart.lua`, **not** the packaged
  systemd unit — without uwsm `graphical-session.target` never activates. `configure_voxtype`
  switches to the Vulkan binary (`sudo voxtype setup gpu --enable`) and downloads the model.
  Visual feedback: the Waybar `custom/voxtype` module (`voxtype status --follow`) plus dunst
  notifications for recording start, stop (processing) and transcription. The floating OSD
  (`voxtype-osd-gtk4`) is deliberately not installed — `gtk4-layer-shell` is left out on purpose. Note
  GTK CSS rejects comma-separated keyframe selectors (`0%, 100%`) — a bad rule kills Waybar.
- Bluetooth (`05_bluetooth.sh` + `wireplumber` stow package), JBL Xtreme facts verified with btmon:
  (1) on power-on the speaker SDP-searches *Handsfree Audio Gateway* and disconnects if absent, so
  HFP AG must stay enabled — `52-bluez-hfp-ag.conf` turns it on (autoswitch-to-headset off,
  `bluez5.auto-connect = [ hfp_hf ]` — not a2dp_sink, a PC-initiated A2DP is what collides) and the
  module deletes the old
  `/etc/wireplumber/.../51-disable-bluez-hfp.conf`; (2) when the PC starts A2DP the speaker closes
  AVDTP ~10 ms after our SetConfiguration (`No reply to SetConfiguration request`) and configures
  itself; sometimes BlueZ 5.87 then wedges a2dp-sink with EBUSY (`br-connection-busy`) until
  `bluetooth.service` restarts. The module installs a *system* unit `bt-a2dp-watchdog.service`
  (needs root, so not in the user-level `systemd-daemons/`). It polls state, not the journal (after a
  suspend the A2DP wedged with no retry, so no log line ever appeared): every 5 s, for each connected
  `Icon: audio-*` device with Audio Sink and no A2DP transport (`dev_<MAC>/sepN/fdN` in `busctl tree`)
  for 15 s it calls `ConnectProfile`; if that fails it restarts bluetoothd (min 30 s apart, max 4 per
  10 min); when the transport returns it runs `pactl set-card-profile ... a2dp-sink` in each user
  session via `runuser`. Adapter can come back as `hci1` after resume, so paths are looked up. Clearing
  the `[Endpoints]` A2DP cache was tried and did not help. It also removes
  the obsolete `reload-btusb.service`. A *different* dual-boot failure — blueman "Unknown error", log
  `Permission denied (13)` / `Too many levels of symbolic links (40)` — is a Windows/Linux link-key
  mismatch: fix with `sudo bash ~/.myscripts/bluetooth/bt-sync-windows-keys.sh`, which copies the
  Windows BR/EDR keys into `/var/lib/bluetooth` (README → "Bluetooth em dual boot com o Windows").
- `03_btrfs.sh`, `04_workspace_ssd.sh` and `05_snapshots.sh` are standalone root scripts run with
  `sudo bash` (not sourced). `04` only acts on an **empty** second SSD (no partitions, no FS
  signatures, no leftover FS at 1 MiB) and requires typing `FORMATAR <serial>`; it is skipped when
  `LABEL=Workspace` already exists. It keeps every path unchanged (bind mounts for user dirs,
  symlinks for tool caches, `/var/lib/docker` and `/var/lib/containerd` mounted in place) and makes
  each empty mountpoint `chattr +i` so nothing is written to the system disk when the SSD is
  missing. Layout lives in the `BINDS`/`SYMLINKS`/`SYSTEM_MOUNTS` arrays; `--dry-run` prints the plan.
  `03_btrfs.sh` checks fstab by **mountpoint**, so it never re-adds `/var/lib/docker` on the system
  disk after `04` moved it. `05` sets snapper limits as `min-max` ranges with `FREE_LIMIT=0.25`
  (works without btrfs quotas) and turns `~/.cache` into its own subvolume (out of home snapshots).
- README references `./pre-install.sh`, but the actual file is `./pre.sh`.

## Hyprland config

Hyprland >= 0.57 only reads **Lua** (`hyprland.lua`); hyprlang `.conf` support was removed upstream.
The other hypr* tools (`hypridle.conf`, `hyprlock.conf`, `hyprpaper.conf`, `hyprsunset.conf`) are
separate programs and still use hyprlang. API reference: `/usr/share/hypr/stubs/hl.meta.lua` and the
packaged example `/usr/share/hypr/hyprland.lua`.

`hypr/.config/hypr/hyprland.lua` is only a dispatcher: it `require`s topic modules in the same dir
(`monitor`, `autostart`, `environment`, `permissions`, `look_and_feel`, `input`, `keybinds`,
`windows_and_workspaces`, and last `laptop`). Edit the relevant topic file, not the dispatcher.
`programs.lua` returns a table of shared program commands (`local programs = require("programs")`).

`laptop.lua` is always loaded on every machine — on a desktop none of its rules match a real device
(no `Lid Switch`, no `XF86Kbd*` keys), so it needs no conditional. Validate any change with
`hyprctl configerrors` (and `hyprctl getoption <opt>` to confirm values): the configs are stowed, so
Hyprland reloads them the moment you save. Autostart (`hl.on("hyprland.start", ...)`) only runs at
compositor startup, not on reload.

Runtime control from scripts also changed: `hyprctl dispatch` takes a Lua dispatcher expression
(`hyprctl dispatch 'hl.dsp.submap("reset")'`, `'hl.dsp.dpms({ action = "off" })'`,
`'hl.dsp.exit()'`), and `hyprctl keyword` is gone — use `hyprctl eval '<lua>'` instead (e.g.
`lid.sh` toggles the panel with `hl.monitor({ output = ..., disabled = true })`).

Hyprland >= 0.57 runs as a realtime task (`SCHED_RR`). `ananicy-cpp`'s default
`cgroup_realtime_workaround = true` moves every RT task into the root cgroup, which pulls Hyprland
out of the logind `session-N.scope`: everything it spawns then has "no session", so logind answers
`challenge` for poweroff/reboot/suspend (the powermenu silently does nothing) and polkit agents die.
`modules/post/01_system_config.sh` writes `/etc/ananicy.d/ananicy.conf` with the workaround off;
check with `cat /proc/$(pgrep -x Hyprland)/cgroup` (must show `session-N.scope`, not `0::/`).
`autostart.lua` still launches polkit-gnome and corectrl through `systemd-run --user --scope` as a
belt-and-braces measure.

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
