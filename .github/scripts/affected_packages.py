"""Which packages a change since <base> can affect, as GitHub Actions outputs:

    python3 .github/scripts/affected_packages.py <base> \
        --matrix pure_packages=text/glyphs,themes

prints `renderers-raylib=true`, `root-build=false`, ... and
`pure_packages=["themes"]`, then `affected=` and every reached package,
comma-separated. `--list NAME=a,b` prints `NAME=` and those of `a,b` that
are reached, comma-separated. An empty or unknown base affects everything.
`--head <commit>` compares with that commit instead of `HEAD`;
`--working-tree` compares the working tree, untracked files included.
"""

import argparse
import json
import pathlib
import re
import subprocess
import sys

CHANGES_TO_EVERY_JOB = (".github/workflows/ci.yml", ".github/actions/", ".github/scripts/")
ROOT = "."
ROOT_BUILD_FILES = ("build.zig", "build.zig.zon", "tests")
PATH_DEPENDENCY = re.compile(r'\.path\s*=\s*"([^"]+)"')


def git(*arguments):
    return subprocess.run(["git", *arguments], check=True, capture_output=True, text=True).stdout


def package_directories():
    manifests = git("ls-files", "*/build.zig.zon").split()
    return sorted(str(pathlib.PurePosixPath(manifest).parent) for manifest in manifests)


def path_dependencies(package):
    manifest = pathlib.Path(package, "build.zig.zon").read_text()
    resolved = (pathlib.Path(package, relative).resolve() for relative in PATH_DEPENDENCY.findall(manifest))
    root = pathlib.Path.cwd().resolve()
    return {str(directory.relative_to(root)) for directory in resolved}


def dependency_closure(package, dependencies_of):
    reached, waiting = set(), [package]
    while waiting:
        current = waiting.pop()
        if current in reached:
            continue
        reached.add(current)
        waiting.extend(dependencies_of.get(current, ()))
    return reached


def changed_files(base, head, working_tree=False):
    if not base or set(base) == {"0"}:
        return None
    try:
        git("cat-file", "-e", f"{base}^{{commit}}")
    except subprocess.CalledProcessError:
        return None
    if working_tree:
        untracked = git("ls-files", "--others", "--exclude-standard").split()
        return git("diff", "--name-only", base).split() + untracked
    return git("diff", "--name-only", base, head).split()


def is_under(path, directory):
    return path == directory or path.startswith(directory + "/")


def belongs_to(path, package):
    if package == ROOT:
        return any(is_under(path, file) for file in ROOT_BUILD_FILES)
    return is_under(path, package)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("base", nargs="?", default="")
    parser.add_argument("--head", default=None)
    parser.add_argument("--working-tree", action="store_true")
    parser.add_argument("--matrix", action="append", default=[], metavar="NAME=PACKAGE,...")
    parser.add_argument("--list", action="append", default=[], dest="lists", metavar="NAME=PACKAGE,...")
    arguments = parser.parse_args()
    if arguments.working_tree and arguments.head is not None:
        parser.error("--head and --working-tree cannot be given together")

    packages = package_directories()
    dependencies_of = {package: path_dependencies(package) for package in (*packages, ROOT)}
    changed = changed_files(arguments.base, arguments.head or "HEAD", arguments.working_tree)
    changes_everything = changed is None or any(path.startswith(CHANGES_TO_EVERY_JOB) for path in changed)

    affected = {}
    for package in packages:
        closure = dependency_closure(package, dependencies_of)
        affected[package] = changes_everything or any(belongs_to(path, member) for path in changed for member in closure)

    outputs = {package.replace("/", "-"): affected[package] for package in packages}
    outputs["root-build"] = changes_everything or any(belongs_to(path, ROOT) for path in changed)
    for line in (f"{name}={'true' if value else 'false'}" for name, value in outputs.items()):
        print(line)
    print(f"affected={','.join(package for package in packages if affected[package])}")

    def reached_of(option, argument):
        name, _, listed = argument.partition("=")
        unknown = [package for package in listed.split(",") if package not in affected]
        if unknown:
            sys.exit(f"{option} {name} names {', '.join(unknown)}, which no build.zig.zon below the root makes a package")
        return name, [package for package in listed.split(",") if affected[package]]

    for matrix in arguments.matrix:
        name, reached = reached_of("--matrix", matrix)
        print(f"{name}={json.dumps(reached)}")
    for listed in arguments.lists:
        name, reached = reached_of("--list", listed)
        print(f"{name}={','.join(reached)}")


if __name__ == "__main__":
    main()
