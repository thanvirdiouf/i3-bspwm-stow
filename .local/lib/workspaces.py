#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Shared workspace locks, i3 tiling and bspwm session controls."""
from contextlib import contextmanager
import fcntl, json, os, signal, struct, subprocess, sys, time
def display_path(prefix):
    display = os.environ.get("DISPLAY", "default").replace("/", "_")
    return os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), f"{prefix}-{os.getuid()}-{display}")
def session_lock(prefix):
    lock = open(f"{display_path(prefix)}.lock", "a")
    try: fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        lock.close()
        raise SystemExit(0)
    return lock
@contextmanager
def scroll_burst(state_path):
    """Yield True on the first event after 350 ms of quiet, holding the lock through the switch."""
    with open(state_path, "a+") as state:
        fcntl.flock(state, fcntl.LOCK_EX); now = time.monotonic(); state.seek(0); previous = state.read().strip()
        # Every wheel event extends the gesture, including suppressed events.
        state.seek(0); state.truncate(); state.write(str(now)); state.flush()
        yield not previous or now - float(previous) >= 0.35

# i3 wheel gestures and tiling
def i3_scroll():
    state_dir = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), f"i3-workspace-scroll-{os.getuid()}")
    os.makedirs(state_dir, mode=0o700, exist_ok=True)
    with scroll_burst(os.path.join(state_dir, "last-event")) as first_event:
        if first_event: subprocess.run(["i3-msg", "workspace", f"{sys.argv[1]}_on_output"], check=True, stdout=subprocess.DEVNULL)

HEADER = struct.Struct("=6sII")
MAGIC = b"i3-ipc"
EVENT = 1 << 31
CHANGES = {EVENT: {"focus", "init", "reload", "restored"}, EVENT | 1: None,  # all output changes
    EVENT | 3: {"focus", "new", "close", "move", "floating", "fullscreen_mode"}}
def receive(stream):
    # A buffered socket read handles fragmented headers and payloads.
    header = stream.read(HEADER.size)
    if len(header) != HEADER.size: raise ConnectionError("i3 disconnected")
    magic, size, kind = HEADER.unpack(header)
    if magic != MAGIC: raise ConnectionError("Invalid i3 IPC header")
    data = stream.read(size)
    if len(data) != size: raise ConnectionError("i3 disconnected")
    return kind, json.loads(data)
def send(connection, kind, payload=""):
    data = payload.encode(); connection.write(HEADER.pack(MAGIC, len(data), kind) + data); connection.flush()
def request(connection, kind, payload=""):
    send(connection, kind, payload); reply_kind, reply = receive(connection)
    if reply_kind != kind: raise ConnectionError("Unexpected i3 IPC reply")
    return reply
def focused_path(node, ancestors=()):
    if node.get("focused"): return (*ancestors, node)
    if not (node.get("nodes") or node.get("floating_nodes")): return ()
    path = (*ancestors, node)
    for child in node.get("nodes", []) + node.get("floating_nodes", []):
        if result := focused_path(child, path): return result
    return ()
def split_command(tree):
    path = focused_path(tree)
    if len(path) < 2: return None
    leaf, parent = path[-1], path[-2]
    # Respect floating windows, manually selected groups, tabs and stacks.
    if not leaf.get("window") or leaf.get("nodes"): return None
    if any(node.get("type") == "floating_con"
        or node.get("floating") in ("auto_on", "user_on") or node.get("layout") in ("tabbed", "stacked")
        or (node.get("type") == "con" and node.get("fullscreen_mode", 0)) for node in path):
        return None
    rect = leaf["rect"]
    if not rect["width"] or not rect["height"]: return None
    direction = "h" if rect["width"] >= rect["height"] else "v"
    selector = f'[con_id={leaf["id"]}] split'; command = f"{selector} {direction}"
    if parent.get("layout") != "split" + direction: return command
    if len(parent.get("nodes", [])) == 1: return None
    # Wrap first to split just this tile on the same axis.
    opposite = "v" if direction == "h" else "h"; return f"{selector} {opposite}; {command}"
def prepare(connection):
    command = split_command(request(connection, 4))  # GET_TREE
    if command:
        for result in request(connection, 0, command):
            if not result.get("success"): print(f"dwindle: {result.get('error', 'split failed')}", file=sys.stderr)
def connect(path, timeout=None):
    import socket
    with socket.socket(socket.AF_UNIX) as sock: sock.settimeout(timeout); sock.connect(path); return sock.makefile("rwb")
def listen(path, enabled):
    with connect(path, 5) as commands, connect(path) as events:
        send(events, 2, json.dumps(["window", "workspace", "output", "tick", "shutdown"]))
        # Events may arrive before the subscription reply.
        while True:
            kind, reply = receive(events)
            if kind == 2:
                if not reply.get("success"): raise ConnectionError("i3 rejected event subscription")
                break
        if enabled: prepare(commands)
        while True:
            kind, event = receive(events)
            if kind == EVENT | 6:  # Shutdown
                return enabled, event.get("change") == "exit"
            if kind == EVENT | 7:
                if event.get("payload") != "dwindle-toggle": continue
                enabled = not enabled; print(f"dwindle: {'enabled' if enabled else 'disabled'}", flush=True)
            elif kind not in CHANGES or (CHANGES[kind] and event.get("change") not in CHANGES[kind]): continue
            if enabled: prepare(commands)
def dwindle():
    with session_lock("i3-dwindle"):
        enabled = True
        while True:
            try:
                path = subprocess.check_output(["i3", "--get-socketpath"], text=True).strip()
                enabled, exiting = listen(path, enabled)
                if exiting: return
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                print(f"dwindle: reconnecting: {error}", file=sys.stderr, flush=True)
            time.sleep(1)

# bspwm session and hotkeys
def bsp(*args, check=True): return subprocess.run(['bspc', *args], check=check, capture_output=True, text=True).stdout.strip()
def desktops():
    """Keep global names 1..10, distributing them only on first setup."""
    def monitors(): return json.loads(bsp('wm', '-d'))['monitors']
    def entries(displays): return [(m, d) for m in displays for d in m['desktops']]
    displays = monitors(); existing = {d['name'] for _, d in entries(displays)}
    for i in range(10):
        if str(i + 1) not in existing:
            monitor = displays[i * len(displays) // 10]; bsp('monitor', str(monitor['id']), '-a', str(i + 1))
    # Refresh after every mutation. Never remove the last desktop or a live tree.
    defaults = [d['id'] for _, d in entries(monitors()) if d['name'] == 'Desktop']
    for desktop_id in defaults:
        current = entries(monitors()); desktop = next(d for _, d in current if d['id'] == desktop_id)
        removable = [d for m, d in current if d['root'] is None and len(m['desktops']) > 1]
        if desktop in removable:
            bsp('desktop', str(desktop_id), '-r')
            continue
        free = next((d for d in removable if d['name'] == '10'), None)
        if free: bsp('desktop', str(free['id']), '-r'); name = free['name']
        else: names = {d['name'] for _, d in current}; name = next(str(n) for n in range(11, len(names) + 12) if str(n) not in names)
        bsp('desktop', str(desktop_id), '-n', name)
def occupied_target(world, direction):
    """Cycle occupied desktops on the focused monitor, including from an empty one."""
    monitor = next(m for m in world['monitors'] if m['id'] == world['focusedMonitorId']); desktops = monitor['desktops']
    def occupied(node):
        if not node or node.get('hidden', False): return False
        if node.get('client') is not None: return True
        return occupied(node.get('firstChild')) or occupied(node.get('secondChild'))
    current = next(i for i, d in enumerate(desktops) if d['id'] == monitor['focusedDesktopId'])
    step = -1 if direction == 'prev' else 1
    for distance in range(1, len(desktops)):
        desktop = desktops[(current + step * distance) % len(desktops)]
        if occupied(desktop['root']): return str(desktop['id'])
    return None
def scroll(direction):
    with scroll_burst(display_path("bspwm-scroll")) as first_event:
        if first_event:
            target = occupied_target(json.loads(bsp('wm', '-d')), direction)
            if target: bsp('desktop', '-f', target, check=False)
def resize(direction):
    # Try the outside edge, then the opposite edge for tiles at the screen edge.
    first, second, dx, dy = {'west': ('left', 'right', '-40', '0'), 'east': ('right', 'left', '40', '0'),
        'north': ('top', 'bottom', '0', '-40'), 'south': ('bottom', 'top', '0', '40')}[direction]
    for edge in (first, second):
        if not subprocess.run(['bspc', 'node', '-z', edge, dx, dy], capture_output=True).returncode: break
def stop(*_): raise SystemExit()
def session():
    from pathlib import Path
    from contextlib import suppress
    import shutil
    with session_lock('spectre-bspwm'):
        config = Path(os.environ.get('XDG_CONFIG_HOME', str(Path.home() / '.config')))
        env = dict(os.environ, XDG_CURRENT_DESKTOP='bspwm', SPECTRE_WM='bspwm')
        children = []; commands = [['python3', '-S', __file__, 'monitors'],
            ['sh', '-c', 'export SXHKD_PID=$$ SXHKD_SHELL=/bin/sh; exec sxhkd -c "$1"', 'sxhkd', str(config / 'sxhkd/sxhkdrc')],
            ['sh', str(config / 'quickshell/control.sh'), 'picom'],
            ['sh', str(config / 'quickshell/control.sh'), 'bar'], ['xss-lock', '--transfer-sleep-lock', '--', str(config / 'i3/lock.sh')],
            ['nm-applet'], ['kdeconnect-indicator'], ['/usr/lib/policykit-1-gnome/polkit-gnome-authentication-agent-1'],
            ['dex', '--autostart', '--environment', 'bspwm'], [str(Path.home() / '.local/bin/wallpaper-switcher'), '--restore']]
        signal.signal(signal.SIGTERM, stop)
        try:
            with open(f"{display_path('spectre-bspwm')}.log", 'a') as log:
                for command in commands:
                    if shutil.which(command[0]):
                        children.append(subprocess.Popen(command, env=env, stdout=log, stderr=log, start_new_session=True))
                failures = 0
                while failures < 3:
                    time.sleep(1); connected = subprocess.run(['bspc', 'query', '-M'], stdout=subprocess.DEVNULL,
                                               stderr=subprocess.DEVNULL).returncode == 0
                    failures = 0 if connected else failures + 1
        finally:
            for child in children:
                if child.poll() is None:
                    with suppress(ProcessLookupError): os.killpg(child.pid, signal.SIGTERM)

def watch_monitors():
    with session_lock('bspwm-monitors'):
        signal.signal(signal.SIGTERM, stop); failures = 0
        while failures < 3:
            events = subprocess.Popen(['bspc', 'subscribe', 'monitor_add', 'monitor_remove'], stdout=subprocess.PIPE, text=True)
            try:
                desktops()
                for _ in events.stdout: desktops(); failures = 0
            except (subprocess.SubprocessError, OSError, ValueError) as error: print(f'bspwm monitors: {error}', flush=True)
            finally: events.terminate(); events.wait()
            failures += 1
            time.sleep(1)

def main():
    action, *args = sys.argv[1:]
    if action == 'desktops': desktops()
    elif action == 'session': session()
    elif action == 'monitors': watch_monitors()
    elif action == 'scroll': scroll(args[0])
    elif action == 'resize': resize(args[0])
    elif action == 'focus-mode':
        current = json.loads(bsp('query', '-T', '-n', 'focused')); state = current.get('client', {}).get('state')
        selector = 'any.local.tiled' if state == 'floating' else 'any.local.floating'; bsp('node', '-f', selector, check=False)
    elif action == 'scheme':
        scheme = bsp('config', 'automatic_scheme')
        bsp('config', 'automatic_scheme', 'alternate' if scheme == 'longest_side' else 'longest_side')
    elif action == 'reload':
        from pathlib import Path
        subprocess.run(['sh', str(Path(__file__).resolve().parents[2] / '.config/bspwm/bspwmrc')], check=True)
        if os.environ.get('SXHKD_PID'):
            os.kill(int(os.environ['SXHKD_PID']), signal.SIGUSR1)
    elif action == 'logout':
        answer = subprocess.run(['rofi', '-dmenu', '-p', 'Log out of bspwm?'],
                                input='No\nYes\n', text=True, capture_output=True).stdout.strip()
        if answer == 'Yes': bsp('quit')
    else: raise SystemExit('Unknown bspwm action')

if __name__ == "__main__":
    if sys.argv[1:] in (["prev"], ["next"]): i3_scroll()
    elif sys.argv[1:] == ["dwindle"]:
        dwindle()
    else: main()
