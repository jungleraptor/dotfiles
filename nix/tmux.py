"""Open projects and Git worktrees in tmux from a shell or a tmux popup."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tomllib


WORKTREE_PROJECTS = {
    (Path.home() / "code" / name).resolve(): settings
    for name, settings in json.loads(os.environ.pop("TMUX_WORKTREE_PROJECTS", "{}")).items()
}


def pick(prompt, choices):
    if not choices:
        raise SystemExit(f"No {prompt.lower()}s found in ~/code.")
    # Hide the index in fzf so we never have to parse a displayed name or path.
    menu = "".join(f"{i}\t{' '.join(label.splitlines())}\n" for i, (label, _) in enumerate(choices))
    result = subprocess.run(
        [
            "fzf",
            "--height=100%",
            "--no-multi",
            "--delimiter=\t",
            "--with-nth=2..",
            f"--prompt={prompt}> ",
        ],
        input=menu,
        stdout=subprocess.PIPE,
        text=True,
    )
    if result.returncode in (1, 130):
        raise SystemExit(0)
    result.check_returncode()
    return choices[int(result.stdout.split("\t", 1)[0])][1]


def projects():
    return sorted(p for p in (Path.home() / "code").glob("[!.]*") if p.is_dir())


def worktrees(repo):
    """Return (path, branch, session name) for each checkout, main first."""
    data = subprocess.check_output(
        ["git", "-C", repo, "worktree", "list", "--porcelain", "-z"], stderr=subprocess.PIPE
    )
    trees = []
    for record in os.fsdecode(data).rstrip("\0").split("\0\0"):
        fields = {}
        for line in record.split("\0"):
            key, _, value = line.partition(" ")
            fields[key] = value
        path = Path(fields["worktree"]).resolve()
        branch = fields.get("branch", "").removeprefix("refs/heads/")
        if not trees:
            project = path.name
            name = project
        else:
            label = branch or f"detached-{fields['HEAD'][:8]}"
            name = f"{project}({label})"
        trees.append((path, branch, name))
    return trees


def sessions():
    # list-sessions also fails when the first session has yet to start a server.
    result = subprocess.run(
        ["tmux", "list-sessions", "-F", "#{session_id}\t#{session_name}\t#{session_path}"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    for line in result.stdout.splitlines():
        session, name, path = line.split("\t", 2)
        yield session, name, Path(path).resolve()


def open_checkout(path, name, command=()):
    # The starting directory identifies a checkout even after a branch or session
    # rename. A tmux session ID also avoids ambiguous prefix matches on names.
    used = set()
    for session, existing, directory in sessions():
        if directory == path:
            return session
        used.add(existing)
    base = name.replace(".", "-").replace(":", "-")
    name = base
    suffix = 2
    while name in used:
        name = f"{base}-{suffix}"
        suffix += 1
    args = ["tmux", "new-session", "-d", "-P", "-F", "#{session_id}", "-s", name, "-c", path]
    return subprocess.check_output([*args, *command], text=True).strip()


def sessionizer(directory=None):
    if directory is not None:
        path = Path(directory).expanduser().resolve()
        if not path.is_dir():
            raise SystemExit(f"Directory not found: {path}")
        return open_checkout(path, path.name)

    folders = {}
    for project in projects():
        root = project.resolve()
        if root in folders:
            continue  # Already listed as another project's worktree.
        folders[root] = project.name
        if not (project / ".git").exists():
            continue
        try:
            trees = worktrees(project)
        except subprocess.CalledProcessError:
            # A broken checkout should not hide the other projects.
            continue
        for path, _, name in trees:
            if path.is_dir():
                folders[path] = name

    choices = []
    for session, name, path in sessions():
        checkout = folders.pop(path, name)
        label = name if name == checkout else f"{name}  ({checkout})"
        choices.append((f"[switch] {label}  {path}", (session, name, path)))
    for path, name in folders.items():
        choices.append((f"[new] {name}  {path}", (None, name, path)))
    session, name, path = pick("Session", choices)
    return session or open_checkout(path, name)


def branch_checkout(repo, branch):
    for path, current, name in worktrees(repo):
        if current == branch:
            return path, name
    return None


def run_setup(repo, checkout, environment):
    # Read the source definition even when the selected branch predates it.
    definition = repo / environment
    print(f"Running worktree setup from {definition}", flush=True)
    try:
        with definition.open("rb") as file:
            script = tomllib.load(file)["setup"]["script"]
        if not isinstance(script, str) or not script.strip():
            raise ValueError("expected a nonempty [setup].script")
        result = subprocess.run(
            ["bash", "-c", script],
            cwd=checkout,
            env={**os.environ, "CODEX_SOURCE_TREE_PATH": str(repo)},
        )
        return result.returncode
    except (OSError, ValueError, KeyError, TypeError) as error:
        print(f"Cannot run setup from {definition}: {error}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        return 130


def retry_setup():
    root = subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True)
    checkout = Path(root.rstrip("\n")).resolve()
    repo = worktrees(checkout)[0][0]
    if checkout == repo:
        raise SystemExit("Run tmux-worktrees setup inside a linked worktree.")
    environment = WORKTREE_PROJECTS.get(repo, {}).get("environment")
    if not environment:
        raise SystemExit(f"No worktree setup configured for {repo}.")
    return run_setup(repo, checkout, environment)


def choose_worktree():
    repo = pick("Project", [(p.name, p) for p in projects() if (p / ".git").exists()])
    git = ["git", "-C", repo]
    branches = subprocess.check_output(
        [*git, "for-each-ref", "--format=%(refname:lstrip=2)", "refs/heads/"], text=True
    ).splitlines()
    branch = pick("Branch", [("[new branch]", None)] + [(b, b) for b in branches])
    new = branch is None
    if new:
        branch = input("New branch name: ").strip()
        if not branch:
            raise SystemExit(0)
        subprocess.run(
            [*git, "check-ref-format", "--branch", branch], check=True, stdout=subprocess.DEVNULL
        )

    command = ()
    checkout = None if new else branch_checkout(repo, branch)
    if checkout is None:
        project = WORKTREE_PROJECTS.get(repo.resolve(), {})
        path = repo / ".worktrees" / branch
        if path.exists():
            raise SystemExit(f"Refusing to reuse an existing directory: {path}")
        if project.get("nested"):
            path /= repo.name
        args = ["-b", branch, path] if new else [path, branch]
        subprocess.run([*git, "worktree", "add", *args], check=True)
        checkout = branch_checkout(repo, branch)
        if environment := project.get("environment"):
            # Pass argv directly. The tmux server may predate this picker/config.
            command = (sys.executable, Path(__file__).resolve(), "setup-pane", repo, environment)

    if checkout is None or not checkout[0].is_dir():
        raise SystemExit(f"Missing checkout for {branch}. Check git worktree list in {repo}.")
    return open_checkout(*checkout, command=command)


def main():
    if sys.argv[1] == "setup-pane":
        if run_setup(Path(sys.argv[2]), Path.cwd(), sys.argv[3]):
            print("Worktree setup failed. Retry with: tmux-worktrees setup", flush=True)
        shell = os.environ["SHELL"]
        os.execl(shell, shell, "-l")
    if sys.argv[1:] == ["worktrees", "setup"]:
        sys.exit(retry_setup())
    session = sessionizer(*sys.argv[2:]) if sys.argv[1] == "sessionizer" else choose_worktree()
    client = os.environ.get("TMUX_PICKER_CLIENT")
    if client or os.environ.get("TMUX"):
        command = ["switch-client"]
        if client:
            command.extend(["-c", client])
    else:
        command = ["attach-session"]
    os.execvp("tmux", ["tmux", *command, "-t", session])


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        sys.exit(0)
    except subprocess.CalledProcessError as error:
        if error.stderr:
            print(os.fsdecode(error.stderr).strip(), file=sys.stderr)
        sys.exit(error.returncode)
    except OSError as error:
        sys.exit(str(error))
