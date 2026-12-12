#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""X11 desktop integration for the shell, power menu and bspwm rules."""
import os, subprocess, sys

def floating(class_name):
    import re
    return re.fullmatch(r"^(localsend(_app)?|org\.localsend\.localsend_app|gedit|org\.gnome\.gedit|blueman-manager|pavucontrol|kdeconnect([._-].*)?|org\.kde\.kdeconnect([.-].*)?)$", class_name, re.I)
def consequences(class_name, title):
    if title == "Spectre · Workspaces": return "state=floating center=on border=off layer=above"
    if title == "Spectre · System Monitor": return "state=floating center=on border=off"
    if floating(class_name): return "state=floating center=on"
    return ""
def window_rules(window_id, class_name, *_):
    subprocess.run(['xprop', '-id', window_id, '-f', '_SPECTRE_BSPWM', '32c',
                    '-set', '_SPECTRE_BSPWM', '1'], capture_output=True, timeout=2)
    title = subprocess.run(["xprop", "-id", window_id, "_NET_WM_NAME", "WM_NAME"], capture_output=True, text=True, timeout=2).stdout
    title = next((line.split(' = ', 1)[1].strip('"') for line in title.splitlines() if ' = ' in line), '')
    print(consequences(class_name, title))

def leaves(node):
    if not node: return []
    if node.get('client'): return [node]
    return leaves(node.get('firstChild')) + leaves(node.get('secondChild'))
def model(world):
    workspaces = []; focused = 0; recency = {entry['desktopId']: index for index, entry in enumerate(world.get('focusHistory', []))}
    for monitor in world['monitors']:
        rect = monitor.get('rectangle', dict(x=0, y=0, width=1920, height=1080))
        width, height = max(1, rect['width']), max(1, rect['height'])
        for desktop in monitor['desktops']:
            nodes = leaves(desktop.get('root')); name = desktop['name']; active = desktop['id'] == monitor['focusedDesktopId']
            current = active and monitor['id'] == world['focusedMonitorId']; windows = []
            for node in nodes:
                if node.get('hidden'): continue
                client = node['client']
                state = client.get('state'); key = 'floatingRectangle' if state == 'floating' else 'tiledRectangle'
                g = rect if state == 'fullscreen' else client.get(key, node.get('rectangle', rect))
                windows.append(dict(app=client.get('className') or 'Window',
                    x=(g['x'] - rect['x']) / width, y=(g['y'] - rect['y']) / height,
                    width=g['width'] / width, height=g['height'] / height))
            workspaces.append(dict(name=name, number=int(name) if name.isdigit() else -1,
                active=active, focused=current, recency=recency.get(desktop['id'], -1),
                windows=windows, occupied=bool(windows), monitor=dict(name=monitor['name']),
                urgent=any(n['client'].get('urgent') for n in nodes)))
            if current: focused = desktop.get('focusedNodeId', 0)
    return dict(workspaces=workspaces), focused
def snapshot(world):
    import json
    state, focused = model(world); title = 'Desktop'
    if focused:
        result = subprocess.run(['xprop', '-notype', '-id', str(focused), '_NET_WM_NAME', 'WM_NAME'],
                                text=True, capture_output=True, timeout=2)
        for line in result.stdout.splitlines():
            if ' = "' in line:
                raw = line.split(' = ', 1)[1]
                try: title = json.loads(raw)
                except ValueError: title = raw.strip('"')
                break
    state['title'] = title
    return json.dumps(state, ensure_ascii=False)
def watch_state(height):
    import json, signal, select
    def stop(*_): raise SystemExit()
    bar_height = int(height); signal.signal(signal.SIGTERM, stop)
    # Binary nonblocking reads avoid text buffering swallowing pending events.
    events = subprocess.Popen(['bspc', 'subscribe', 'report'], stdout=subprocess.PIPE); monitors = []; previous = None
    try:
        while True:
            world = json.loads(subprocess.check_output(['bspc', 'wm', '-d'], text=True, timeout=2)); monitors = world['monitors']
            for monitor in monitors:
                if monitor['padding']['top'] != bar_height:
                    subprocess.run(['bspc', 'config', '-m', monitor['name'], 'top_padding', str(bar_height)],
                                   check=False, stderr=subprocess.DEVNULL)
            current = snapshot(world)
            if current != previous: print(current, flush=True); previous = current
            ready, _, _ = select.select([events.stdout], [], [], 1)
            if ready and not os.read(events.stdout.fileno(), 65536): break
    except (OSError, ValueError, subprocess.SubprocessError) as error: print(f'bspwm state: {error}', file=sys.stderr)
    finally:
        for monitor in monitors: subprocess.run(['bspc', 'config', '-m', monitor['name'], 'top_padding', '0'],
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        events.terminate(); events.wait()

INTERFACE = "org.kde.StatusNotifierItem"
def property_value(service, path, interface, name):
    import json
    cmd = ["busctl", "--user", "--json=short", "get-property", service, path, interface, name]
    result = subprocess.run(cmd, check=True, capture_output=True, text=True, timeout=2); return json.loads(result.stdout)["data"]
def tray_action(*args):
    if len(args) != 4 or args[1] not in {"Activate", "SecondaryActivate", "ContextMenu"}:
        raise ValueError("Expected ITEM_ID ACTION X Y")
    item_id, action = args[:2]; x, y = (str(int(value)) for value in args[2:]); watcher = "org.kde.StatusNotifierWatcher"
    items = property_value(watcher, "/StatusNotifierWatcher", watcher, "RegisteredStatusNotifierItems")
    for item in items:
        service, separator, suffix = item.partition("/"); path = "/" + suffix if separator else "/StatusNotifierItem"
        try: candidate = property_value(service, path, INTERFACE, "Id")
        except (subprocess.SubprocessError, KeyError, ValueError): continue  # An app may disappear while the menu is opening.
        if candidate == item_id:
            subprocess.run(["busctl", "--user", "call", service, path, INTERFACE, action, "ii", x, y], check=True, timeout=3)
            return
    raise ValueError(f"Tray item disappeared: {item_id}")

def held(keymap, keycodes): return any(code and keymap[code // 8] & (1 << (code % 8)) for code in keycodes)
def super_release():
    import ctypes, ctypes.util, time
    x11 = ctypes.CDLL(ctypes.util.find_library('X11')); x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p; x11.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
    x11.XKeysymToKeycode.restype = ctypes.c_ubyte; x11.XQueryKeymap.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
    x11.XCloseDisplay.argtypes = [ctypes.c_void_p]; display = x11.XOpenDisplay(None)
    if not display: raise SystemExit('Cannot observe Super keys without an X11 display')
    try:
        keys = [x11.XKeysymToKeycode(display, key) for key in (0xffeb, 0xffec)]; keymap = (ctypes.c_ubyte * 32)()
        while True:
            x11.XQueryKeymap(display, keymap)
            if not held(keymap, keys):
                print('released', flush=True)
                return
            time.sleep(.02)
    finally: x11.XCloseDisplay(display)

def wake_lock():
    import ctypes, ctypes.util, socket, select
    x11 = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
    xss = ctypes.CDLL(ctypes.util.find_library("Xss") or "libXss.so.1"); x11.XOpenDisplay.argtypes = [ctypes.c_char_p]
    x11.XOpenDisplay.restype = ctypes.c_void_p; x11.XCloseDisplay.argtypes = [ctypes.c_void_p]
    x11.XConnectionNumber.argtypes = [ctypes.c_void_p]; x11.XSync.argtypes = [ctypes.c_void_p, ctypes.c_int]
    xss.XScreenSaverQueryVersion.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_int)]
    xss.XScreenSaverSuspend.argtypes = [ctypes.c_void_p, ctypes.c_int]
    display = x11.XOpenDisplay(None)
    if not display: raise RuntimeError("Cannot enable wake lock without an X11 display")
    inhibitor = None
    try:
        major, minor = ctypes.c_int(), ctypes.c_int()
        if not xss.XScreenSaverQueryVersion(display, ctypes.byref(major), ctypes.byref(minor)):
            raise RuntimeError("X11 screen saver extension is unavailable")
        if (major.value, minor.value) < (1, 1): raise RuntimeError("Wake lock requires X11 screen saver extension 1.1")
        manager = dbus.Interface(
            dbus.SystemBus().get_object("org.freedesktop.login1", "/org/freedesktop/login1"), "org.freedesktop.login1.Manager")
        inhibitor = manager.Inhibit("idle:sleep", "Rofi", "Power menu wake lock enabled", "block").take()
        # The X server releases this per-client suspension on disconnect.
        # This also suppresses DPMS without changing the user's timeouts.
        xss.XScreenSaverSuspend(display, True); x11.XSync(display, False); notify_socket = os.environ["NOTIFY_SOCKET"]
        if notify_socket.startswith("@"): notify_socket = "\0" + notify_socket[1:]
        with socket.socket(socket.AF_UNIX, socket.SOCK_DGRAM) as notify: notify.sendto(b"READY=1", notify_socket)
        # Stop blocking sleep if the X server closes the display connection.
        display_events = select.poll()
        display_events.register(x11.XConnectionNumber(display), select.POLLHUP | select.POLLERR); display_events.poll()
    finally:
        x11.XCloseDisplay(display)
        if inhibitor is not None: os.close(inhibitor)

if __name__ == "__main__":
    action, *args = sys.argv[1:]
    if action == "state": watch_state(*args)
    elif action == "window-rules": window_rules(*args)
    elif action == "super-release": super_release()
    elif action == "wake-lock":
        import dbus
        try: wake_lock()
        except (OSError, RuntimeError, dbus.DBusException) as error: print(f"Wake lock failed: {error}", file=sys.stderr); sys.exit(1)
    elif action == "tray":
        try: tray_action(*args)
        except (OSError, subprocess.SubprocessError, KeyError, ValueError) as error:
            print(f"Tray action failed: {error}", file=sys.stderr); sys.exit(1)
    else: raise SystemExit("Unknown desktop action")
