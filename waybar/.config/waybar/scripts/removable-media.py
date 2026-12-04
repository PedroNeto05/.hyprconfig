#!/usr/bin/python3
"""
Pendrive / HD externo na bandeja da waybar.

    removable-media.py          -> vigia o udisks2 e mantem o icone da
                                   bandeja vivo enquanto houver dispositivo
    removable-media.py --tray   -> o icone em si (lancado pelo modo acima)

O icone so existe enquanto ha dispositivo removivel conectado. O clique abre
um menu GTK desenhado pela propria waybar (via dbusmenu), entao ele usa o
mesmo estilo dos outros menus (styles/menu.css). Por dispositivo: "Abrir"
cada particao (monta se preciso) e "Ejetar" (desmonta tudo e desliga o
dispositivo, que pode ser removido em seguida).

Por que dois processos: a waybar mostra itens "passivos" da bandeja
(show-passive-items), entao esconder o icone com status PASSIVE nao funciona.
O processo do icone sai quando o ultimo dispositivo some; a conexao D-Bus
fecha e a waybar remove o item. O vigia o recria quando outro aparece.

Removivel = drive no barramento USB (pendrive, HD/SSD externo, leitor de
cartao USB) ou marcado como removivel (cartao SD no leitor interno). Discos
internos (SATA/NVMe) nunca entram.

Acoes via udisksctl: montar e desligar dispositivo removivel da sessao ativa
nao pede senha (regras padrao do polkit do udisks2).
"""

import fcntl
import os
import subprocess
import sys
import threading
import time

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib  # noqa: E402

UDISKS = "org.freedesktop.UDisks2"
I_BLOCK = UDISKS + ".Block"
I_DRIVE = UDISKS + ".Drive"
I_FS = UDISKS + ".Filesystem"
I_PART = UDISKS + ".Partition"
I_ENC = UDISKS + ".Encrypted"

ICON_GLYPH = "\U000F0553"  # nf-md-usb
ICON_COLOR = (0xC6 / 255, 0xD0 / 255, 0xF5 / 255)  # mesmo texto dos modulos da direita
G_DRIVE, G_OPEN, G_EJECT = "\U000F02CA", "\U000F0770", "\U000F01EA"

NOTIFY_TAG = "removable-media"


# --------------------------------------------------------------------------
# Leitura do udisks2
# --------------------------------------------------------------------------


def prop(obj, iface, name, default=None):
    proxy = obj.get_interface(iface)
    if proxy is None:
        return default
    value = proxy.get_cached_property(name)
    return default if value is None else value.unpack()


def bytestring(value):
    """Propriedades 'ay' do udisks (caminhos) chegam como lista de bytes."""
    return bytes(value).rstrip(b"\0").decode(errors="replace") if value else ""


def human_size(size):
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if size < 1000 or unit == "TB":
            return f"{size:.0f} {unit}" if unit == "B" or size >= 10 else f"{size:.1f} {unit}"
        size /= 1000
    return ""


def is_removable_drive(drive):
    if prop(drive, I_DRIVE, "ConnectionBus") == "usb":
        return True
    return bool(prop(drive, I_DRIVE, "Removable") or prop(drive, I_DRIVE, "MediaRemovable"))


def scan(manager):
    """
    Lista os drives removiveis com midia:
      [{"name", "path", "dev", "volumes": [{"label", "dev", "mountpoint"}]}]
    """
    objects = manager.get_objects()
    drives = {}
    for obj in objects:
        path = obj.get_object_path()
        if obj.get_interface(I_DRIVE) is None or not is_removable_drive(obj):
            continue
        # Leitor de cartao vazio, drive optico sem disco etc.
        if not prop(obj, I_DRIVE, "MediaAvailable", True):
            continue
        name = " ".join(
            p for p in (prop(obj, I_DRIVE, "Vendor", ""), prop(obj, I_DRIVE, "Model", "")) if p.strip()
        ).strip()
        size = prop(obj, I_DRIVE, "Size", 0)
        drives[path] = {
            "name": name or "Dispositivo removível",
            "size": human_size(size) if size else "",
            "path": path,
            "dev": "",
            "volumes": [],
        }

    blocks = {o.get_object_path(): o for o in objects if o.get_interface(I_BLOCK) is not None}

    def owner_drive(block):
        """Drive do bloco; um LUKS aberto pertence ao drive do bloco cifrado."""
        drive = prop(block, I_BLOCK, "Drive", "/")
        if drive == "/":
            backing = prop(block, I_BLOCK, "CryptoBackingDevice", "/")
            if backing in blocks:
                drive = prop(blocks[backing], I_BLOCK, "Drive", "/")
        return drive

    for path, block in blocks.items():
        drive = drives.get(owner_drive(block))
        if drive is None or prop(block, I_BLOCK, "HintIgnore", False):
            continue
        dev = bytestring(prop(block, I_BLOCK, "PreferredDevice")) or bytestring(prop(block, I_BLOCK, "Device"))
        if block.get_interface(I_PART) is None and prop(block, I_BLOCK, "CryptoBackingDevice", "/") == "/":
            drive["dev"] = dev  # o disco inteiro (/dev/sdX), usado no power-off
        if block.get_interface(I_FS) is None:
            continue
        mounts = prop(block, I_FS, "MountPoints", [])
        label = prop(block, I_BLOCK, "IdLabel", "") or prop(block, I_BLOCK, "HintName", "")
        size = prop(block, I_BLOCK, "Size", 0)
        drive["volumes"].append(
            {
                "label": label or f"{os.path.basename(dev)} ({human_size(size)})",
                "dev": dev,
                "mountpoint": bytestring(mounts[0]) if mounts else "",
                "encrypted": prop(block, I_BLOCK, "CryptoBackingDevice", "/") != "/",
                "backing": bytestring(prop(blocks[prop(block, I_BLOCK, "CryptoBackingDevice")], I_BLOCK, "Device"))
                if prop(block, I_BLOCK, "CryptoBackingDevice", "/") in blocks
                else "",
            }
        )

    result = [d for d in drives.values() if d["dev"]]
    for d in result:
        d["volumes"].sort(key=lambda v: v["dev"])
    return sorted(result, key=lambda d: d["dev"])


def new_manager():
    return Gio.DBusObjectManagerClient.new_for_bus_sync(
        Gio.BusType.SYSTEM,
        Gio.DBusObjectManagerClientFlags.NONE,
        UDISKS,
        "/org/freedesktop/UDisks2",
        None,
        None,
        None,
    )


def on_change(manager, callback, delay_ms=400):
    """Chama callback (agrupado) sempre que algo muda no udisks2."""
    pending = {"id": 0}

    def fire():
        pending["id"] = 0
        callback()
        return GLib.SOURCE_REMOVE

    def schedule(*_args):
        if not pending["id"]:
            pending["id"] = GLib.timeout_add(delay_ms, fire)

    manager.connect("object-added", schedule)
    manager.connect("object-removed", schedule)
    manager.connect("interface-added", schedule)
    manager.connect("interface-removed", schedule)
    manager.connect("interface-proxy-properties-changed", schedule)


# --------------------------------------------------------------------------
# Acoes
# --------------------------------------------------------------------------


def notify(title, body, urgency="normal", icon="drive-removable-media"):
    subprocess.Popen(
        ["notify-send", "-a", "Dispositivos", "-u", urgency, "-i", icon,
         "-h", f"string:x-dunst-stack-tag:{NOTIFY_TAG}", title, body],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )


def udisksctl(*args):
    """Roda udisksctl; devolve (ok, saida). Erros do udisks vem no stderr."""
    proc = subprocess.run(["udisksctl", *args], capture_output=True, text=True)
    out = (proc.stdout + proc.stderr).strip()
    return proc.returncode == 0, out


def error_text(out):
    if "target is busy" in out or "DeviceBusy" in out or "is busy" in out:
        return "Está em uso. Feche os arquivos e programas que usam o dispositivo e tente de novo."
    if "NotAuthorized" in out:
        return "Sem permissão (polkit)."
    # Mensagem do udisks: "Error ...: GDBus.Error:org.freedesktop.UDisks2.Error.X: texto"
    return out.rsplit(": ", 1)[-1] if out else "Erro desconhecido."


def in_background(fn):
    def wrapper(*args):
        threading.Thread(target=fn, args=args, daemon=True).start()
    return wrapper


@in_background
def open_volume(volume):
    path = volume["mountpoint"]
    if not path:
        ok, out = udisksctl("mount", "-b", volume["dev"])
        if not ok:
            notify("Não foi possível abrir", f"{volume['label']}: {error_text(out)}", "critical")
            return
        # "Mounted /dev/sdd1 at /run/media/pedro/pedro"
        path = out.split(" at ", 1)[-1].rstrip(".") if " at " in out else ""
    if path:
        subprocess.Popen(["xdg-open", path], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


@in_background
def eject_drive(drive):
    notify("Ejetando…", drive["name"], icon="media-eject")
    for volume in drive["volumes"]:
        if not volume["mountpoint"]:
            continue
        ok, out = udisksctl("unmount", "-b", volume["dev"])
        if not ok:
            notify("Não foi possível ejetar", f"{drive['name']}: {error_text(out)}", "critical", "media-eject")
            return
    # LUKS aberto: fecha o volume cifrado antes de desligar.
    for volume in drive["volumes"]:
        if volume["encrypted"] and volume["backing"]:
            ok, out = udisksctl("lock", "-b", volume["backing"])
            if not ok:
                notify("Não foi possível ejetar", f"{drive['name']}: {error_text(out)}", "critical", "media-eject")
                return
    # Garante que o cache foi gravado antes de cortar a energia.
    subprocess.run(["sync"])
    ok, out = udisksctl("power-off", "-b", drive["dev"])
    if ok:
        notify("Pode remover", f"{drive['name']} foi ejetado com segurança.", icon="media-eject")
    else:
        # Alguns leitores de cartao nao aceitam power-off; desmontado ja e seguro.
        notify("Desmontado", f"{drive['name']}: já pode remover ({error_text(out)}).", icon="media-eject")


# --------------------------------------------------------------------------
# Icone da bandeja (--tray)
# --------------------------------------------------------------------------


def render_icon(directory):
    """Desenha o glifo Nerd Font num PNG, para combinar com os icones da barra."""
    gi.require_version("Pango", "1.0")
    gi.require_version("PangoCairo", "1.0")
    import cairo
    from gi.repository import Pango, PangoCairo

    size = 64
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    ctx = cairo.Context(surface)
    layout = PangoCairo.create_layout(ctx)
    layout.set_font_description(Pango.FontDescription(f"JetBrainsMono Nerd Font Propo {size * 0.85}px"))
    layout.set_text(ICON_GLYPH, -1)
    ink, _ = layout.get_pixel_extents()
    ctx.set_source_rgb(*ICON_COLOR)
    ctx.move_to((size - ink.width) / 2 - ink.x, (size - ink.height) / 2 - ink.y)
    PangoCairo.show_layout(ctx, layout)
    surface.write_to_png(os.path.join(directory, "removable-media.png"))


def run_tray():
    gi.require_version("Gtk", "3.0")
    gi.require_version("AppIndicator3", "0.1")
    from gi.repository import AppIndicator3, Gtk

    icon_dir = os.path.join(GLib.get_user_runtime_dir(), "removable-media")
    os.makedirs(icon_dir, exist_ok=True)
    render_icon(icon_dir)

    indicator = AppIndicator3.Indicator.new(
        "removable-media", "removable-media", AppIndicator3.IndicatorCategory.HARDWARE
    )
    indicator.set_icon_theme_path(icon_dir)
    indicator.set_icon_full("removable-media", "Dispositivos removíveis")
    indicator.set_title("Dispositivos removíveis")
    indicator.set_status(AppIndicator3.IndicatorStatus.ACTIVE)

    manager = new_manager()

    def item(label, callback=None):
        mi = Gtk.MenuItem(label=label)
        if callback is None:
            mi.set_sensitive(False)
        else:
            mi.connect("activate", lambda _mi: callback())
        return mi

    def rebuild():
        drives = scan(manager)
        if not drives:
            Gtk.main_quit()
            return
        menu = Gtk.Menu()
        menu.append(item("Dispositivos removíveis"))
        for drive in drives:
            menu.append(Gtk.SeparatorMenuItem())
            title = f"{G_DRIVE}   {drive['name']}" + (f"  ·  {drive['size']}" if drive["size"] else "")
            menu.append(item(title))
            for volume in drive["volumes"]:
                menu.append(item(f"{G_OPEN}   Abrir “{volume['label']}”", lambda v=volume: open_volume(v)))
            menu.append(item(f"{G_EJECT}   Ejetar", lambda d=drive: eject_drive(d)))
        menu.show_all()
        indicator.set_menu(menu)

    on_change(manager, rebuild)
    rebuild()
    Gtk.main()


# --------------------------------------------------------------------------
# Vigia (modo padrao)
# --------------------------------------------------------------------------


def run_watcher():
    lock_path = os.path.join(GLib.get_user_runtime_dir(), "removable-media.lock")
    lock = open(lock_path, "w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit(0)  # ja tem um rodando

    manager = new_manager()
    loop = GLib.MainLoop()
    state = {"child": None, "last_start": 0.0}

    def ensure_tray():
        child = state["child"]
        if child is not None and child.poll() is None:
            return GLib.SOURCE_REMOVE
        if not scan(manager):
            return GLib.SOURCE_REMOVE
        # Evita laco caso o icone morra logo ao subir.
        wait = 3 - (time.monotonic() - state["last_start"])
        if wait > 0:
            GLib.timeout_add(int(wait * 1000) + 50, ensure_tray)
            return GLib.SOURCE_REMOVE
        state["last_start"] = time.monotonic()
        child = subprocess.Popen([sys.executable, os.path.abspath(__file__), "--tray"])
        state["child"] = child
        GLib.child_watch_add(GLib.PRIORITY_DEFAULT, child.pid, lambda *_: (child.poll(), ensure_tray()))
        return GLib.SOURCE_REMOVE

    on_change(manager, ensure_tray)
    ensure_tray()
    loop.run()


if __name__ == "__main__":
    if "--tray" in sys.argv[1:]:
        run_tray()
    else:
        run_watcher()
