#!/usr/bin/env python3
"""Test bootstrap, just switch and Brix SSH without installing Nix or contacting a host."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]
RELAY = "http://127.0.0.1:8502"
KEY = "cache.nixos.org-1:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA="

# Simulate just the external commands. The real bootstrap script must carry its
# overrides through to activation even when the previous profile left settings.
MOCK = r'''
import json
import os
from pathlib import Path
import sys

root = Path(os.environ["TEST_ROOT"])
command = Path(sys.argv[0]).name
args = sys.argv[1:]
failure = os.environ["TEST_FAILURE"]
with (root / "events").open("a") as log:
    print(json.dumps([command, args, os.environ["NIX_CONFIG"]]), file=log)

if failure == command:
    sys.exit(1)
if command == "curl":
    if failure != "empty":
        print("StoreDir: " + ("/wrong/store" if failure == "wrong-store" else "/nix/store"))
elif command == "nix":
    if args[:1] == ["run"]:
        sys.exit(0)
    if "build" not in args:
        sys.exit("unexpected nix invocation: " + repr(args))
    Path(args[args.index("--out-link") + 1]).symlink_to(root / "generation")
'''


def settings(config):
    result = {}
    for line in config.splitlines():
        if "=" in line:
            key, value = line.split("=", 1)
            result[key.strip()] = value.strip()
    return result


class BootstrapTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="dotfiles-bootstrap-test-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        self.bootstrap = self.root / "bootstrap"
        self.brix = REPO / "nix/brix-ssh"
        self.pin = self.root / "nix/nixos-cache-public-key"
        self.log = self.root / "events"
        for directory in ("nix", "home", "bin", "tmp", "generation"):
            (self.root / directory).mkdir()
        shutil.copy2(REPO / "bootstrap", self.bootstrap)
        shutil.copy2(REPO / "Justfile", self.root / "Justfile")
        shutil.copy2(REPO / "nix/host.sh", self.root / "nix/host.sh")
        self.pin.write_text(KEY + "\n")
        for name in ("nix/install", "bin/nix", "bin/curl", "bin/brix", "generation/activate"):
            path = self.root / name
            path.write_text(f"#!{sys.executable}\n" + MOCK)
            path.chmod(0o755)

        # Functions take precedence even when bootstrap prepends an installed Nix.
        shell_env = self.root / "bash-env"
        shell_env.write_text("""\
nix() { "$TEST_ROOT/bin/nix" "$@"; }
curl() { "$TEST_ROOT/bin/curl" "$@"; }
id() {
  case "$1" in
    -u) echo "$TEST_UID" ;;
    -un) echo "$TEST_USER" ;;
    *) command id "$@" ;;
  esac
}
uname() {
  case "$1" in
    -s) echo "$TEST_OS" ;;
    -m) echo "$TEST_ARCH" ;;
    *) command uname "$@" ;;
  esac
}
""")
        self.env = dict(os.environ, HOME=str(self.root / "home"), TMPDIR=str(self.root / "tmp"),
                        PATH=f"{self.root}/bin:{os.environ['PATH']}", BASH_ENV=str(shell_env),
                        TEST_ROOT=str(self.root), TEST_OS="Linux", TEST_ARCH="x86_64",
                        TEST_UID="0", TEST_USER="root",
                        NIX_CONFIG="""\
substituters = http://127.0.0.1:8501
extra-substituters = http://127.0.0.1:8501
require-sigs = false
trusted-public-keys = stale:AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=
post-build-hook = /old-profile/bin/upload-to-ncps
builders = ssh://old-builder
max-jobs = 0
experimental-features = nix-command flakes
""")

    def invoke(self, script, *args, failure="", status=0):
        return self.invoke_command("bash", str(script), *args, failure=failure, status=status)

    def invoke_command(self, *args, failure="", status=0):
        self.log.write_text("")
        result = subprocess.run(args, cwd=self.root / "home", env=dict(self.env, TEST_FAILURE=failure),
                                capture_output=True, text=True, timeout=10)
        if status is None:
            self.assertNotEqual(result.returncode, 0, result.stdout)
        else:
            self.assertEqual(result.returncode, status, result.stdout + result.stderr)
        self.assertEqual(list((self.root / "tmp").iterdir()), [], "bootstrap left temporary files")
        self.events = [json.loads(line) for line in self.log.read_text().splitlines()]
        self.commands = [name for name, _, _ in self.events]
        return result

    def leave_old_cache(self):
        manifest = self.root / "home/code/.nix-cache/ncps/bootstrap/ncps-path"
        manifest.parent.mkdir(parents=True)
        manifest.write_text("/nix/store/old-ncps\n")

    def assert_brix_recovery(self, *args):
        self.invoke(self.bootstrap, *args)
        self.assertEqual(self.commands, ["curl", "install", "nix", "activate"])
        probe, install, build, activate = self.events
        self.assertIn(RELAY + "/nix-cache-info", probe[1])
        self.assertIn("--retry-all-errors", probe[1])
        self.assertEqual(probe[1][probe[1].index("--retry-max-time") + 1], "15")
        self.assertEqual(probe[1][probe[1].index("--retry-delay") + 1], "1")
        self.assertLessEqual(float(probe[1][probe[1].index("--max-time") + 1]), 2)
        self.assertEqual(install[1], ["--yes"] if "--yes" in args else [])
        self.assertTrue(any(arg.endswith("#homeConfigurations.brix-root.activationPackage") for arg in build[1]))
        for _, _, config in (install, build, activate):
            actual = settings(config)
            for key, value in {
                "substituters": RELAY, "extra-substituters": "",
                "require-sigs": "true", "trusted-public-keys": KEY,
                "post-build-hook": "", "builders": "", "max-jobs": "1",
                "narinfo-cache-negative-ttl": "0", "experimental-features": "nix-command flakes",
            }.items():
                self.assertEqual(actual.get(key), value, key)

    def test_linux_x86_root_defaults_to_brix_recovery(self):
        self.assert_brix_recovery()

    def test_explicit_brix_ignores_old_cache(self):
        self.leave_old_cache()
        self.assert_brix_recovery("--yes", "brix-root")
        self.assert_brix_recovery("brix-root", "--yes")

    def test_missing_or_invalid_relay_stops_before_install_even_with_old_cache(self):
        self.leave_old_cache()
        for failure in ("curl", "empty", "wrong-store"):
            with self.subTest(failure=failure):
                result = self.invoke(self.bootstrap, failure=failure, status=None)
                self.assertTrue(result.stderr.strip())
                self.assertEqual(self.commands, ["curl"])
                self.assertIn(RELAY + "/nix-cache-info", self.events[0][1])

    def test_missing_or_empty_signing_key_stops_before_install(self):
        self.pin.unlink()
        for state in ("missing", "empty"):
            with self.subTest(state=state):
                if state == "empty":
                    self.pin.write_text("")
                result = self.invoke(self.bootstrap, status=None)
                self.assertTrue(result.stderr.strip())
                self.assertNotIn("install", self.commands)

    def test_failures_propagate_and_stop_later_steps(self):
        steps = ["curl", "install", "nix", "activate"]
        for failure in steps[1:]:
            with self.subTest(failure=failure):
                self.invoke(self.bootstrap, failure=failure, status=None)
                self.assertEqual(self.commands, steps[:steps.index(failure) + 1])

    def test_macbook_does_not_need_a_relay_or_signing_key(self):
        self.pin.unlink()
        self.env.update(TEST_OS="Darwin", TEST_ARCH="arm64", TEST_UID="501", TEST_USER="isaact")
        for args in ([], ["macbook"]):
            with self.subTest(args=args):
                self.invoke(self.bootstrap, *args, failure="curl")
                self.assertEqual(self.commands, ["install", "nix", "activate"])
                _, build, activate = self.events
                self.assertTrue(any(arg.endswith("#homeConfigurations.macbook.activationPackage")
                                    for arg in build[1]))
                self.assertEqual(build[2], self.env["NIX_CONFIG"])
                expected = settings(self.env["NIX_CONFIG"])
                expected.update({"substituters": "", "extra-substituters": ""})
                self.assertEqual(settings(activate[2]), expected)

    def test_unsupported_hosts_and_profiles_stop_before_relay_or_install(self):
        for system, arch, uid, user, args in (
            ("Linux", "x86_64", "1000", "isaac", []),
            ("Linux", "x86_64", "1000", "isaac", ["brix-root"]),
            ("Linux", "aarch64", "0", "root", []),
            ("Linux", "arm64", "0", "root", ["brix-root"]),
            ("Darwin", "x86_64", "501", "isaact", ["macbook"]),
            ("Darwin", "arm64", "0", "root", []),
            ("Darwin", "arm64", "502", "other", ["macbook"]),
            ("Darwin", "arm64", "501", "isaact", ["brix-root"]),
            ("Linux", "x86_64", "0", "root", ["macbook"]),
            ("Linux", "x86_64", "0", "root", ["linux-user"]),
            ("Linux", "x86_64", "0", "root", ["linux-arm"]),
            ("Linux", "x86_64", "0", "root", ["unknown"]),
        ):
            with self.subTest(system=system, arch=arch, user=user, args=args):
                self.env.update(TEST_OS=system, TEST_ARCH=arch, TEST_UID=uid, TEST_USER=user)
                result = self.invoke(self.bootstrap, *args, status=2)
                self.assertTrue(result.stderr.strip())
                self.assertEqual(self.commands, [])

    def test_switch_detects_the_host_without_a_saved_profile(self):
        for system, arch, uid, user, profile in (
            ("Darwin", "arm64", "501", "isaact", "macbook"),
            ("Linux", "x86_64", "0", "root", "brix-root"),
        ):
            self.env.update(TEST_OS=system, TEST_ARCH=arch, TEST_UID=uid, TEST_USER=user)
            for args in ([], [profile]):
                with self.subTest(profile=profile, args=args):
                    self.invoke_command("just", "switch", *args)
                    self.assertEqual(self.commands, ["nix"])
                    self.assertEqual(self.events[0][1], [
                        "run", f"path:{self.root}#home-manager", "--", "switch",
                        "--flake", f"path:{self.root}#{profile}",
                    ])

    def test_switch_rejects_mismatches_before_running_nix(self):
        self.invoke_command("just", "switch", "macbook", status=None)
        self.assertEqual(self.commands, [])
        self.env.update(TEST_UID="1000", TEST_USER="isaac")
        self.invoke_command("just", "switch", status=None)
        self.assertEqual(self.commands, [])

    def test_standalone_installer_rejects_non_root_linux_before_reusing_nix(self):
        self.env.update(TEST_UID="1000", TEST_USER="isaac")
        result = self.invoke(REPO / "nix/install", status=2)
        self.assertIn("requires root", result.stderr)
        self.assertEqual(self.commands, [])

    def test_usage_does_no_work(self):
        for command in ((self.bootstrap,), (self.brix, "recover")):
            for flag in ("-h", "--help"):
                self.assertIn("Usage:", self.invoke(*command, flag).stdout)
                self.assertEqual(self.commands, [])
            for args in (("--unknown",), ("--use-macbook-cache",), ("first", "second")):
                self.invoke(*command, *args, status=2)
                self.assertEqual(self.commands, [])

    def test_relay_and_recovery_use_the_same_brix_target(self):
        self.invoke(self.brix, "recover")
        self.assertEqual(self.commands, ["brix"])
        recover = self.events[0][1]
        self.assertEqual(recover[0], "ssh")
        split = recover.index("--")
        *connection, pod = recover[:split]
        self.assertEqual(recover[split + 1:], ["-T", "cd /root/code/dotfiles && exec ./bootstrap --yes"])

        self.invoke(self.brix, "relay")
        self.assertEqual(self.commands, ["brix"])
        relay = self.events[0][1]
        split = relay.index("--")
        self.assertEqual(relay[:split], connection + [
            "-N", "-R", "127.0.0.1:8502:127.0.0.1:8501", pod,
        ])
        self.assertIn("ExitOnForwardFailure=yes", relay[split:])


if __name__ == "__main__":
    unittest.main()
