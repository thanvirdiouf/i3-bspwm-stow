"""Exercise the Mint installer with isolated, fake host commands."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


class Installer(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.home = Path(directory.name)
        self.bin = self.home / "bin"
        self.bin.mkdir()
        self.log = self.home / "log"
        self.env = dict(os.environ, PATH=f"{self.bin}:/usr/bin:/bin",
                        HOME=str(self.home), LOG=str(self.log))
        self.stub("sudo", 'echo "sudo $*" >> "$LOG"')
        self.stub("guix", '''
echo "guix $*" >> "$LOG"
case "$1 $2" in
    "home build") echo "$HOME/build" ;;
    "home reconfigure") ln -s "$HOME/build" "$HOME/.guix-home" ;;
esac''')
        self.stub("nix", '''
echo "nix $*" >> "$LOG"
if [ "$2" = list ]; then
    echo '{"elements":{"picom":{},"quickshell":{},"nixGLDefault":{},"other":{}}}'
fi''')
        profile = self.home / "build/profile/bin"
        profile.mkdir(parents=True)
        for name in "Hyprland quickshell picom waybar fuzzel grim slurp wl-copy mako".split():
            self.stub(profile / name, 'exit 0')

    def stub(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/sh\nset -eu\n" + body + "\n")
        path.chmod(0o755)

    def install(self):
        return subprocess.run([str(ROOT / "guix/install")], env=self.env,
                              capture_output=True, text=True, timeout=5)

    def test_retires_only_replaced_packages_after_activation(self):
        result = self.install()
        self.assertEqual(result.returncode, 0, result.stderr)
        calls = self.log.read_text().splitlines()
        self.assertIn("guix home reconfigure home.scm", calls[:-1])
        self.assertEqual(calls[-1], "nix profile remove quickshell picom nixGLDefault")

    def test_invalid_config_keeps_existing_session(self):
        self.stub(self.home / "build/profile/bin/Hyprland", "exit 1")
        self.assertNotEqual(self.install().returncode, 0)
        self.assertNotIn("reconfigure", self.log.read_text())
        self.assertNotIn("nix profile remove", self.log.read_text())

    def test_build_failure_keeps_nix(self):
        self.stub("guix", 'echo "$*" >> "$LOG"; [ "$1" != home ]')
        self.assertNotEqual(self.install().returncode, 0)
        self.assertNotIn("nix profile remove", self.log.read_text())

    def test_existing_config_blocks_install_before_sudo(self):
        (self.home / ".config/hypr").mkdir(parents=True)
        self.assertNotEqual(self.install().returncode, 0)
        self.assertFalse(self.log.exists())
