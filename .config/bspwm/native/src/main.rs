// SPDX-License-Identifier: GPL-3.0-or-later
use std::ptr::{self, NonNull};
use x11_dl::xlib::{self, Xlib};
pub struct XDisplay { pub xlib: Xlib, raw: NonNull<xlib::Display>, }
impl XDisplay {
    pub fn open() -> Result<Self, String> {
        let xlib = Xlib::open().map_err(|error| error.to_string())?;
        // A null display name selects the X11 display from the environment.
        let raw = NonNull::new(unsafe { (xlib.XOpenDisplay)(ptr::null()) }).ok_or("cannot open the X11 display")?;
        Ok(Self { xlib, raw })
    }
    pub fn as_ptr(&self) -> *mut xlib::Display { self.raw.as_ptr() }
}
impl Drop for XDisplay { fn drop(&mut self) { unsafe { (self.xlib.XCloseDisplay)(self.raw.as_ptr()) }; } }

fn main() -> std::process::ExitCode {
    let path = std::env::args_os().next().unwrap_or_default();
    match std::path::Path::new(&path).file_name().and_then(|s| s.to_str()) {
        Some("scroll") => scroll::run(),
        Some("super-release") => super_release::run(),
        Some("window-rules") => window_rules::run(),
        _ => std::process::ExitCode::from(2),
    }
}

mod scroll {
    use serde::{de::IgnoredAny, Deserialize};
    use std::{env, error::Error, fs::OpenOptions, io::{self, Read, Seek, Write}, path::PathBuf, process::{Command, ExitCode, Stdio}};
    use std::os::unix::{ffi::OsStringExt, fs::OpenOptionsExt};
    const QUIET_INTERVAL: f64 = 0.35;
    #[derive(Deserialize)] #[serde(rename_all = "camelCase")] struct World { focused_monitor_id: u32, monitors: Vec<Monitor>, }
    #[derive(Deserialize)] #[serde(rename_all = "camelCase")] struct Monitor { id: u32, focused_desktop_id: u32, desktops: Vec<Desktop>, }
    #[derive(Deserialize)] struct Desktop { id: u32, root: Option<Node>, }
    #[derive(Deserialize)] #[serde(rename_all = "camelCase")] struct Node {
        #[serde(default)] hidden: bool, client: Option<IgnoredAny>, first_child: Option<Box<Node>>, second_child: Option<Box<Node>>,
    }
    impl Node {
        fn occupied(&self) -> bool {
            let occupied = |child: &Option<Box<Node>>| child.as_deref().is_some_and(Node::occupied);
            !self.hidden && (self.client.is_some() || occupied(&self.first_child) || occupied(&self.second_child))
        }
    }
    #[derive(Clone, Copy)] enum Direction { Next, Previous, }
    fn occupied_target(world: &World, direction: Direction) -> Option<u32> {
        let monitor = world.monitors.iter().find(|m| m.id == world.focused_monitor_id)?; let desktops = &monitor.desktops;
        let current = desktops.iter().position(|d| d.id == monitor.focused_desktop_id)?; let (before, after) = desktops.split_at(current);
        let after = &after[1..]; let occupied = |desktop: &&Desktop| desktop.root.as_ref().is_some_and(Node::occupied);
        match direction {
            Direction::Next => after.iter().chain(before).find(occupied),
            Direction::Previous => before.iter().rev().chain(after.iter().rev()).find(occupied),
        }.map(|desktop| desktop.id)
    }
    fn state_path() -> PathBuf {
        let runtime = env::var_os("XDG_RUNTIME_DIR").unwrap_or_else(|| "/tmp".into());
        let mut display = env::var_os("DISPLAY").unwrap_or_else(|| "default".into()).into_vec();
        for byte in &mut display { if *byte == b'/' { *byte = b'_'; } }
        let uid = unsafe { libc::getuid() }; let mut file = format!("bspwm-scroll-{uid}-").into_bytes(); file.extend(display);
        PathBuf::from(runtime).join(std::ffi::OsString::from_vec(file))
    }
    fn monotonic_seconds() -> io::Result<f64> {
        let mut now = libc::timespec { tv_sec: 0, tv_nsec: 0, };
        // CLOCK_MONOTONIC shares an epoch across invocations and the Python fallback.
        if unsafe { libc::clock_gettime(libc::CLOCK_MONOTONIC, &mut now) } != 0 { return Err(io::Error::last_os_error()); }
        Ok(now.tv_sec as f64 + now.tv_nsec as f64 / 1_000_000_000.0)
    }
    fn scroll(direction: Direction) -> Result<(), Box<dyn Error>> {
        let mut state = OpenOptions::new().read(true).write(true).create(true).truncate(false).mode(0o600).custom_flags(libc::O_NOFOLLOW)
            .open(state_path())?;
        state.lock()?; let now = monotonic_seconds()?; let mut previous = String::new(); state.read_to_string(&mut previous)?;
        // Every event extends the gesture, with the same on-disk format as Python.
        state.rewind()?; state.set_len(0)?; writeln!(&mut state, "{now}")?;
        if previous.trim().parse::<f64>().is_ok_and(|time| now - time < QUIET_INTERVAL) { return Ok(()); }
        let snapshot = Command::new("bspc").args(["wm", "-d"]).output()?;
        if !snapshot.status.success() { return Err(format!("bspc wm -d failed: {}", String::from_utf8_lossy(&snapshot.stderr).trim()).into()); }
        let mut parser = serde_json::Deserializer::from_slice(&snapshot.stdout);
        // A long, one-sided split tree can exceed serde_json's default depth.
        parser.disable_recursion_limit(); let world = World::deserialize(&mut parser)?; parser.end()?;
        if let Some(target) = occupied_target(&world, direction) {
            // Stay locked through focus. Ignore a desktop disappearing between requests.
            Command::new("bspc").args(["desktop", "-f", &target.to_string()]).stdout(Stdio::null()).stderr(Stdio::null()).status()?;
        }
        Ok(())
    }
    pub fn run() -> ExitCode {
        let mut args = env::args().skip(1);
        let direction = match (args.next().as_deref(), args.next()) {
            (Some("next"), None) => Direction::Next, (Some("prev"), None) => Direction::Previous,
            _ => { eprintln!("Usage: scroll next|prev"); return ExitCode::from(2); }
        };
        match scroll(direction) { Ok(()) => ExitCode::SUCCESS, Err(error) => { eprintln!("bspwm scroll: {error}"); ExitCode::FAILURE } }
    }
    #[cfg(test)] mod tests {
        use super::*;
        fn world() -> World {
            serde_json::from_str(r#"{"focusedMonitorId": 1, "monitors": [
                    {"id": 1, "focusedDesktopId": 4, "desktops": [
                        {"id": 2, "root": {"client": {}}},
                        {"id": 4, "root": null}, {"id": 5, "root": {"hidden": true, "firstChild": {"client": {}}}},
                        {"id": 6, "root": {"firstChild": {"hidden": true, "client": {}}}},
                        {"id": 8, "root": {"firstChild": {"client": null}, "secondChild": {"client": {}}}}
                    ]}, {"id": 2, "focusedDesktopId": 10, "desktops": [{"id": 10, "root": {"client": {}}}]}
                ]}"#).unwrap()
        }
        #[test] fn scrolls_from_an_empty_desktop_and_wraps_among_visible_clients() {
            let mut world = world();
            assert_eq!(occupied_target(&world, Direction::Next), Some(8));
            assert_eq!(occupied_target(&world, Direction::Previous), Some(2));
            world.monitors[0].focused_desktop_id = 8; assert_eq!(occupied_target(&world, Direction::Next), Some(2));
            world.monitors[0].focused_desktop_id = 2; assert_eq!(occupied_target(&world, Direction::Previous), Some(8));
        }
        #[test] fn skips_other_monitors_when_there_is_no_local_target() {
            let mut world = world(); world.monitors[0].desktops.pop(); world.monitors[0].focused_desktop_id = 2;
            assert_eq!(occupied_target(&world, Direction::Next), None); assert_eq!(occupied_target(&world, Direction::Previous), None);
        }
    }
}

mod super_release {
    use crate::XDisplay;
    use std::{process::ExitCode, thread, time::Duration};
    fn held(keymap: &[u8; 32], keycode: u8) -> bool { keycode != 0 && keymap[usize::from(keycode / 8)] & (1 << (keycode % 8)) != 0 }
    pub fn run() -> ExitCode {
        let display = match XDisplay::open() {
            Ok(display) => display, Err(error) => { eprintln!("Cannot observe Super keys: {error}"); return ExitCode::FAILURE; }
        }; let raw = display.as_ptr();
        // X11 KeySyms for Super_L and Super_R. A missing mapping returns zero.
        let keys = [0xffeb, 0xffec].map(|symbol| unsafe { (display.xlib.XKeysymToKeycode)(raw, symbol) }); let mut keymap = [0; 32];
        loop {
            // Check immediately in case Super was released while the popup was opening.
            unsafe { (display.xlib.XQueryKeymap)(raw, keymap.as_mut_ptr().cast()) };
            if !keys.iter().any(|&keycode| held(&keymap, keycode)) { println!("released"); return ExitCode::SUCCESS; }
            thread::sleep(Duration::from_millis(20));
        }
    }
    #[cfg(test)] mod tests {
        use super::*;
        #[test] fn tracks_both_mapped_keys_and_ignores_an_unmapped_key() {
            let mut keymap = [0; 32]; keymap[0] = 1; keymap[8] = 1; keymap[13] = 1 << 4; assert!(held(&keymap, 64)); assert!(held(&keymap, 108));
            keymap[8] = 0; assert!(!held(&keymap, 64)); assert!(held(&keymap, 108)); assert!(!held(&keymap, 0));
        }
    }
}

mod window_rules {
    use crate::XDisplay;
    use std::{env, ffi::{c_int, c_ulong}, process::ExitCode, ptr, slice};
    use x11_dl::xlib;
    #[derive(Debug, Clone, Copy, Default, PartialEq, Eq)] enum Title { Workspaces, SystemMonitor, #[default] Other, }
    fn consequences(class: &str, title: Title) -> &'static str {
        match title {
            Title::Workspaces => return "state=floating center=on border=off layer=above",
            Title::SystemMonitor => return "state=floating center=on border=off", Title::Other => (),
        }
        // Match the Python rule's case-insensitive comparisons with ASCII letters.
        let class: String = class.chars().map(|letter| match letter {
            'İ' | 'ı' => 'i', 'ſ' => 's', 'K' => 'k', _ => letter.to_ascii_lowercase(),
        }).collect();
        let kde = |prefix: &str, separators: &[char]| class.strip_prefix(prefix)
            .is_some_and(|s| s.is_empty() || (s.starts_with(separators) && !s.contains('\n')));
        if matches!(class.as_str(), "localsend" | "localsend_app" | "org.localsend.localsend_app" | "gedit"
            | "org.gnome.gedit" | "blueman-manager" | "pavucontrol")
            || kde("kdeconnect", &['.', '_', '-']) || kde("org.kde.kdeconnect", &['.', '-']) {
            "state=floating center=on"
        } else { "" }
    }
    fn classify_title(data: &[u8], kind: xlib::Atom) -> Title {
        match data {
            b"Spectre \xc2\xb7 Workspaces" => Title::Workspaces, b"Spectre \xc2\xb7 System Monitor" => Title::SystemMonitor,
            b"Spectre \xb7 Workspaces" if kind == xlib::XA_STRING => Title::Workspaces,
            b"Spectre \xb7 System Monitor" if kind == xlib::XA_STRING => Title::SystemMonitor,
            _ => Title::Other,
        }
    }
    fn read_title(display: &XDisplay, window: xlib::Window, atom: xlib::Atom) -> Option<Title> {
        let (mut kind, mut format, mut length, mut unread) = (0, 0, 0, 0); let mut data = ptr::null_mut();
        // Read 64 bytes at most. An absent property has type None. Free the Xlib result below.
        let status = unsafe {
            (display.xlib.XGetWindowProperty)(display.as_ptr(), window, atom, 0, 16, 0, xlib::AnyPropertyType as _, &mut kind, &mut format, &mut length,
                &mut unread, &mut data)
        };
        let title = if status != 0 || kind == 0 { None }
        else if format == 8 && unread == 0 && !data.is_null() {
            Some(classify_title(unsafe { slice::from_raw_parts(data, length as usize) }, kind))
        } else { Some(Title::Other) };
        if !data.is_null() { unsafe { (display.xlib.XFree)(data.cast()) }; }
        title
    }
    unsafe extern "C" fn ignore_x_error(_: *mut xlib::Display, _: *mut xlib::XErrorEvent) -> c_int {
        0 // The window may already have been destroyed.
    }
    fn window_title(window: xlib::Window) -> Title {
        let Ok(display) = XDisplay::open() else { return Title::Other; }; let raw = display.as_ptr();
        let mut names = [c"_SPECTRE_BSPWM".as_ptr().cast_mut(), c"_NET_WM_NAME".as_ptr().cast_mut()]; let mut atoms = [0; 2];
        // XInternAtoms only reads the names. Format 32 expects native longs.
        unsafe {
            (display.xlib.XSetErrorHandler)(Some(ignore_x_error));
            if (display.xlib.XInternAtoms)(raw, names.as_mut_ptr(), 2, 0, atoms.as_mut_ptr()) == 0 { return Title::Other; }
            let marker: c_ulong = 1;
            (display.xlib.XChangeProperty)(raw, window, atoms[0], xlib::XA_CARDINAL, 32, xlib::PropModeReplace, ptr::from_ref(&marker).cast(), 1);
        }
        read_title(&display, window, atoms[1]).or_else(|| read_title(&display, window, xlib::XA_WM_NAME)).unwrap_or_default()
    }
    pub fn run() -> ExitCode {
        let mut args = env::args_os().skip(1);
        let (Some(id), Some(class)) = (args.next(), args.next()) else {
            eprintln!("Usage: window-rules WINDOW_ID CLASS [INSTANCE CONSEQUENCES]"); return ExitCode::from(2);
        };
        let id = id.to_string_lossy();
        let window = match id.strip_prefix("0x").or_else(|| id.strip_prefix("0X")) {
            Some(hex) => u32::from_str_radix(hex, 16), None => id.parse::<u32>(),
        };
        let Ok(window) = window else { eprintln!("Invalid X11 window ID: {id}"); return ExitCode::from(2); };
        println!("{}", consequences(&class.to_string_lossy(), window_title(window.into())));
        ExitCode::SUCCESS
    }
    #[cfg(test)] mod tests {
        use super::*;
        #[test] fn titles_override_class_rules() {
            assert_eq!(consequences("kitty", classify_title("Spectre · Workspaces".as_bytes(), 0)), "state=floating center=on border=off layer=above");
            assert_eq!(consequences("Gedit", classify_title(b"Spectre \xb7 System Monitor", xlib::XA_STRING)), "state=floating center=on border=off");
            assert_eq!(classify_title(b"Spectre \xc2\xb7 Workspaces Extra", 0), Title::Other);
        }
        #[test] fn utility_classes_match_case_insensitively_with_their_allowed_suffixes() {
            for class in ["Pavucontrol", "org.localsend.LocalSend_App", "KDEConnect_APP", "org.kde.KDEConnect.app", "org.gnome.Gedİt",] {
                assert_eq!(consequences(class, Title::Other), "state=floating center=on");
            }
            for class in ["kitty", "kdeconnector", "org.kde.kdeconnect_app", "gedit-helper",] { assert_eq!(consequences(class, Title::Other), ""); }
        }
    }
}
