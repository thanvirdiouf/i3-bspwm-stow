# Hyprland on Linux Mint

Run the installer from your regular Mint terminal as the user who owns these
dotfiles. Keep the existing Stow links. The installer uses sudo for the Mint
packages and the additional login entry.

```sh
~/.dotfiles/guix/install
```

Guix Home builds Hyprland, Waybar, Fuzzel, Mako, screenshot tools, Quickshell
and Picom. Mint supplies the kernel, NVIDIA driver, LightDM, PAM-backed
swaylock, swayidle, PipeWire and the wlr portal. The installer pulls the
current official Guix channel. Large builds can take time and disk space.
Check `df -h /` before starting. Existing Guix Home installations and
Hyprland configs need merging if they are managed separately.

The script checks the Lua config and launches the X11 tools with `--version`
before activation. It registers **Hyprland (Guix Home)** and then removes
only `quickshell`, `picom` and `nixGLDefault` from the user Nix profile.
The Nix installation and previous profile generations remain available.
Neither LightDM's default nor the active session changes during installation.

## First login

Save your work and log out. Choose **Hyprland (Guix Home)** in LightDM.
If the greeter doesn't list Wayland sessions, switch to a free text console
with Ctrl+Alt+F3, sign in and run `spectre-hyprland` from that console.
The launcher resolves the Nitro's Intel and NVIDIA PCI paths at login to
keep Intel first and the NVIDIA HDMI output available. To test automatic
selection instead, change the launcher and reinstall it.

- **Super+Return** opens Kitty, **Super+A** opens Fuzzel, **Super+E** opens Thunar.
- **Super+1…0** selects a workspace. Add Shift to move the window.
- **Super+arrows** focuses, **Super+Shift+arrows** moves, **Super+W** floats.
- **Alt+Return** toggles fullscreen and **Super+Q** closes the window.
- **Print** copies a screenshot. **Shift+Print** selects a region.
- **Super+L** locks. Verify unlock before relying on suspend.
- **Super+Shift+E** exits. Choose bspwm or i3 at login to return to X11.

Check `hyprctl configerrors` and `hyprctl monitors`, HDMI reconnect, screen
sharing and suspend/resume. In each X11 session check the Quickshell tray,
workspace controls, Picom effects and lock screen. The X11 launchers prefer
the Guix Home binaries independently of the login shell. Waybar runs only
under Hyprland. The GTK portal stays the default on X11.

## Updates and recovery

Edit the source files in `guix/`, then apply them from the repository.

```sh
cd ~/.dotfiles/guix
~/.config/guix/current/bin/guix home reconfigure home.scm
```

Log out and back in to restart the session. With a prior Guix Home generation,
use `~/.config/guix/current/bin/guix home roll-back` to restore it. This does
not revert the separately installed LightDM entry or Nix profile changes.

For first-install recovery, if the Nix removal was the last profile change,
run `nix profile rollback` to restore the previous Nix generation. To use
that generation in X11, bypass the Guix PATH preference in
`.config/quickshell/control.sh`. To hide only the new login option, remove
`/usr/share/wayland-sessions/spectre-hyprland.desktop` and
`/usr/local/bin/spectre-hyprland` with administrator privileges.
