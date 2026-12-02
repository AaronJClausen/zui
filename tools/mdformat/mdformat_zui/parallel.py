import os
import subprocess
import sys
from concurrent.futures import ProcessPoolExecutor

import mdformat._cli

_FLAGS_THAT_FORMAT_NOTHING = {"-h", "--help", "--version"}


def _markdown_files_git_knows() -> list[str]:
    """Tracked and untracked files, minus what `.gitignore` ignores.

    Walking the tree instead descends into every `.zig-cache` and `.git`,
    tens of gigabytes, before `.mdformat.toml`'s excludes are applied.
    """
    listed = subprocess.run(
        ["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--", "*.md"],
        capture_output=True,
        check=True,
        text=True,
    ).stdout
    return [path for path in listed.split("\0") if path and os.path.isfile(path)]


def _format_one(flags_then_path: list[str]) -> int:
    return mdformat._cli.run(flags_then_path)


def main() -> None:
    """Runs mdformat over each file in a process per core, largest first.

    ```sh
    mdformat-zui --check              # every Markdown file git knows
    mdformat-zui --check SPEC.md a.md # only these
    ```

    Flags must take no value, since anything else is read as a path.
    """
    arguments = sys.argv[1:]
    if _FLAGS_THAT_FORMAT_NOTHING.intersection(arguments):
        sys.exit(mdformat._cli.run(arguments))
    flags = [argument for argument in arguments if argument.startswith("-")]
    paths = [argument for argument in arguments if not argument.startswith("-")] or _markdown_files_git_knows()
    largest_first = sorted(paths, key=os.path.getsize, reverse=True)
    with ProcessPoolExecutor() as pool:
        exit_codes = list(pool.map(_format_one, [[*flags, path] for path in largest_first]))
    sys.exit(max(exit_codes, default=0))
