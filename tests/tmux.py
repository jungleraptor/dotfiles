#!/usr/bin/env python3
"""Exercise both pickers with a private tmux server and Git repo."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest


PICKER = Path(__file__).resolve().parents[1] / "nix" / "tmux.py"


class PickerTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name).resolve()
        self.repo = self.home / "code" / "project"
        self.repo.mkdir(parents=True)
        self.env = dict(HOME=str(self.home), TMUX_TMPDIR=str(self.home),
                        PATH=f"{self.home}:{os.environ['PATH']}",
                        REAL_TMUX=shutil.which("tmux"), SHELL=str(self.home / "shell"),
                        HISTFILE=os.devnull,
                        TERM="xterm-256color", GIT_CONFIG_NOSYSTEM="1")
        # Keep machine-specific login scripts out of pane output.
        self.stub("shell", '''
import os
os.execlp("bash", "bash", "--noprofile", "--norc", "-i")
''')
        self.stub("fzf", r'''
from pathlib import Path
import sys

choices = Path.home() / "choices"
query, _, rest = choices.read_text().partition("\n")
choices.write_text(rest)
if not query:
    sys.exit(130)
menu = sys.stdin.read().splitlines()
matches = [row for row in menu if query in row]
if len(matches) != 1:
    sys.exit(f"Expected one match for {query!r} in {menu!r}")
print(matches[0])
''')
        # Resolve the actual target, replacing just the operations that need a tty.
        self.stub("tmux", r'''
import os
from pathlib import Path
import subprocess
import sys

cmd = [os.environ["REAL_TMUX"], "-S", str(Path.home() / "socket"), "-f", "/dev/null"]
args = sys.argv[1:]
if args[0] in ("attach-session", "switch-client"):
    target = args[args.index("-t") + 1]
    result = subprocess.check_output(cmd + ["display-message", "-p", "-t", target,
                                          "#{session_id}\t#{session_path}"])
    (Path.home() / "target").write_bytes(result)
else:
    os.execv(cmd[0], cmd + args)
''')
        self.addCleanup(subprocess.run, [self.home / "tmux", "kill-server"], env=self.env,
                        stderr=subprocess.DEVNULL)
        self.run_cmd("git", "init", "-q", "-b", "main")
        self.run_cmd("git", "-c", "user.name=Test", "-c", "user.email=test@example.com",
                     "commit", "-qm", "initial", "--allow-empty")

    def stub(self, name, body):
        path = self.home / name
        path.write_text(f"#!{sys.executable}\n{body}")
        path.chmod(0o755)

    def run_cmd(self, *args, stdin="", cwd=None):
        return subprocess.check_output(args, cwd=cwd or self.repo, env=self.env, text=True,
                                       input=stdin, timeout=15).strip()

    def pick(self, mode, *choices, stdin=""):
        (self.home / "choices").write_text("\n".join(choices))
        target = self.home / "target"
        target.unlink(missing_ok=True)
        self.run_cmd(sys.executable, PICKER, mode, stdin=stdin)
        if target.exists():
            session, path = target.read_text().strip().split("\t")
            return session, Path(path)

    def test_main_checkout_reuses_project_session(self):
        project = self.pick("sessionizer", "project")
        self.assertEqual(project[1], self.repo)
        self.run_cmd("tmux", "rename-session", "-t", project[0], "custom")
        self.assertEqual(self.pick("worktrees", "project", "main"), project)
        self.assertEqual(self.pick("sessionizer", "custom"), project)

    def test_direct_project_launch_skips_picker_and_reuses_renamed_session(self):
        target = self.home / "target"
        self.run_cmd(sys.executable, PICKER, "sessionizer", self.repo)
        session, path = target.read_text().strip().split("\t")
        self.assertEqual(Path(path), self.repo)
        self.run_cmd("tmux", "rename-session", "-t", session, "custom")
        target.unlink()
        self.run_cmd(sys.executable, PICKER, "sessionizer", self.repo)
        self.assertEqual(target.read_text().strip(), f"{session}\t{self.repo}")

    def test_new_branch_and_rediscovery(self):
        checkout = self.repo / ".worktrees/feature/topic"
        opened = self.pick("worktrees", "project", "[new branch]", stdin="feature/topic\n")
        self.assertEqual(opened[1], checkout)
        branch = self.run_cmd("git", "-C", checkout, "branch", "--show-current")
        self.assertEqual(branch, "feature/topic")
        self.assertEqual(self.pick("sessionizer", "topic"), opened)
        self.run_cmd("tmux", "kill-session", "-t", opened[0])
        self.assertEqual(self.pick("sessionizer", "topic")[1], checkout)

    def configure(self, script, nested=False):
        # Only the source checkout has this untracked environment.
        definition = self.repo / "my setup.toml"
        definition.write_text(f"[setup]\nscript = {json.dumps(script)}\n")
        self.env["TMUX_WORKTREE_PROJECTS"] = json.dumps({
            "project": {"environment": definition.name, "nested": nested}
        })

    def wait_for_shell(self, session):
        # A command sent to the pane must reach an interactive prompt even on failure.
        ready = self.home / "ready"
        ready.unlink(missing_ok=True)
        self.run_cmd("tmux", "send-keys", "-t", session, f"touch '{ready}'", "Enter")
        deadline = time.monotonic() + 5
        while not ready.exists():
            if time.monotonic() > deadline:
                self.fail(self.run_cmd("tmux", "capture-pane", "-pt", session))
            time.sleep(0.05)

    def test_nested_setup_only_on_creation(self):
        self.pick("sessionizer", "project")  # Server predates configuration.
        self.configure('echo "$CODEX_SOURCE_TREE_PATH $PWD" >> runs', nested=True)
        opened = self.pick("worktrees", "project", "[new branch]", stdin="feature/topic\n")
        session, checkout = opened
        self.assertEqual(checkout, self.repo / ".worktrees/feature/topic/project")
        self.wait_for_shell(session)
        self.assertEqual(self.pick("worktrees", "project", "topic"), opened)
        self.assertEqual(self.pick("sessionizer", "topic"), opened)
        self.run_cmd("tmux", "kill-session", "-t", session)
        reopened, _ = self.pick("worktrees", "project", "topic")
        self.wait_for_shell(reopened)
        self.assertEqual((checkout / "runs").read_text(), f"{self.repo} {checkout}\n")
        self.assertFalse((self.repo / "runs").exists())

    def test_failed_setup_and_retry_from_subdirectory(self):
        self.configure("exit 42")
        self.run_cmd("git", "branch", "review")
        session, checkout = self.pick("worktrees", "project", "review")
        self.assertEqual(checkout, self.repo / ".worktrees/review")
        self.wait_for_shell(session)
        self.assertIn("tmux-worktrees setup", self.run_cmd("tmux", "capture-pane", "-pt", session))
        self.configure('echo "$CODEX_SOURCE_TREE_PATH" > retried')
        subdir = checkout / "subdir"
        subdir.mkdir()
        self.run_cmd(sys.executable, PICKER, "worktrees", "setup", cwd=subdir)
        self.assertEqual((checkout / "retried").read_text().strip(), str(self.repo))
        with self.assertRaises(subprocess.CalledProcessError):
            self.run_cmd(sys.executable, PICKER, "worktrees", "setup")
        self.assertFalse((self.repo / "retried").exists())

    def test_invalid_environment_leaves_shell_open(self):
        self.configure("exit 0")
        (self.repo / "my setup.toml").write_text("[setup")
        session, _ = self.pick("worktrees", "project", "[new branch]", stdin="broken\n")
        self.wait_for_shell(session)
        output = self.run_cmd("tmux", "capture-pane", "-pt", session)
        self.assertIn("Cannot run setup", output)
        self.assertIn("tmux-worktrees setup", output)

    def test_external_worktree_with_spaces(self):
        external = self.home / "external review"
        self.run_cmd("git", "worktree", "add", "-q", "-b", "review", external)
        opened = self.pick("sessionizer", "review")
        self.assertEqual(opened[1], external)
        self.assertEqual(self.pick("worktrees", "project", "review"), opened)

    def test_detached_worktree_and_plain_directory(self):
        detached = self.home / "detached"
        self.run_cmd("git", "worktree", "add", "-q", "--detach", detached)
        plain = self.home / "code" / "notes"
        plain.mkdir()
        self.assertEqual(self.pick("sessionizer", "detached")[1], detached)
        self.assertEqual(self.pick("sessionizer", "notes")[1], plain)

    def test_existing_branches_with_colliding_session_names(self):
        sessions = []
        for branch in ("feature.one", "feature-one"):
            self.run_cmd("git", "branch", branch)
            session, path = self.pick("worktrees", "project", branch)
            self.assertEqual(path, self.repo / ".worktrees" / branch)
            self.assertEqual(self.run_cmd("git", "-C", path, "branch", "--show-current"), branch)
            sessions.append(session)
        self.assertNotEqual(*sessions)

    def test_cancel(self):
        self.assertIsNone(self.pick("sessionizer", ""))
        self.assertIsNone(self.pick("worktrees", "project", ""))
        self.assertFalse((self.repo / ".worktrees").exists())


if __name__ == "__main__":
    unittest.main()
