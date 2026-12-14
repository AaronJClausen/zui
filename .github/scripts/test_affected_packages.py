import pathlib
import re
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent / "affected_packages.py"
REPOSITORY_ROOT = SCRIPT.parents[2]
NO_COMMIT = "1234567890abcdef1234567890abcdef12345678"


def git(directory, *arguments):
    return subprocess.run(
        ["git", "-c", "user.name=test", "-c", "user.email=test@example.com", *arguments],
        cwd=directory,
        check=True,
        capture_output=True,
        text=True,
    ).stdout.strip()


def manifest(*path_dependencies):
    dependencies = "".join(f'        .d{index} = .{{ .path = "{path}" }},\n' for index, path in enumerate(path_dependencies))
    return f".{{\n    .name = .test,\n    .dependencies = .{{\n{dependencies}    }},\n}}\n"


def write(directory, relative, text):
    path = pathlib.Path(directory, relative)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text)


def run_script(directory, *arguments):
    completed = subprocess.run(
        ["python3", str(SCRIPT), *arguments], cwd=directory, capture_output=True, text=True
    )
    lines = dict(line.split("=", 1) for line in completed.stdout.splitlines())
    return completed, lines


def packages_named_by_workflow(workflow_text):
    named = set(re.findall(r"outputs\.([A-Za-z0-9_-]+)", workflow_text))
    for line in workflow_text.splitlines():
        for argument in re.findall(r"--list\s+[\w-]+=(\S+)", line):
            named.update(argument.split(","))
    return named


def packages_of_push_lists(workflow_text):
    named = set()
    for argument in re.findall(r"--list\s+packages-[\w-]*=(\S+)", workflow_text):
        named.update(argument.split(","))
    return named


def packages_of_full_matrix(full_workflow_text):
    lines = full_workflow_text.splitlines()
    start = next(index for index, line in enumerate(lines) if line.strip() == "package:")
    listed = []
    for line in lines[start + 1 :]:
        entry = re.fullmatch(r"\s*-\s+(\S+)\s*", line)
        if entry is None:
            break
        listed.append(entry.group(1))
    return set(listed)


def packages_with_a_job_of_their_own(push_workflow_text, package_directories):
    block = re.search(r"^    outputs:\n((?:      .*\n)+)", push_workflow_text, re.MULTILINE)
    output_names = re.findall(r"^      ([\w-]+):", block.group(1), re.MULTILINE) if block else []
    return {
        directory
        for directory in package_directories
        if directory.replace("/", "-") in output_names
    }


def packages_run_by_full_workflow(full_workflow_text):
    run = packages_of_full_matrix(full_workflow_text)
    run.update(re.findall(r"working-directory:\s+([\w/.-]+)\s*$", full_workflow_text, re.MULTILINE))
    run.update(re.findall(r'name:\s+"([\w/.-]+):', full_workflow_text))
    return run


def packages_without_a_job(workflow_text, package_directories):
    named = packages_named_by_workflow(workflow_text)
    return [
        directory
        for directory in package_directories
        if directory.replace("/", "-") not in named and directory not in named
    ]


class ChangeInSmallRepository(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.directory = temporary.name
        git(self.directory, "init", "--quiet")
        write(self.directory, "build.zig.zon", manifest("core", "leaf", "alone"))
        write(self.directory, "build.zig", "// root\n")
        write(self.directory, "core/build.zig.zon", manifest())
        write(self.directory, "core/core.zig", "// core\n")
        write(self.directory, "leaf/build.zig.zon", manifest("../core"))
        write(self.directory, "leaf/leaf.zig", "// leaf\n")
        write(self.directory, "alone/build.zig.zon", manifest())
        write(self.directory, "alone/alone.zig", "// alone\n")
        git(self.directory, "add", "-A")
        git(self.directory, "commit", "--quiet", "-m", "first")
        self.first_commit = git(self.directory, "rev-parse", "HEAD")

    def change_and_commit(self, relative, text="// changed\n"):
        write(self.directory, relative, text)
        git(self.directory, "add", "-A")
        git(self.directory, "commit", "--quiet", "-m", "change")

    def reached(self, *arguments):
        completed, lines = run_script(self.directory, *arguments)
        self.assertEqual(completed.returncode, 0, completed.stderr)
        return lines

    def test_change_in_core_reaches_the_packages_that_name_it(self):
        self.change_and_commit("core/core.zig")
        lines = self.reached(self.first_commit)
        self.assertEqual((lines["core"], lines["leaf"], lines["alone"]), ("true", "true", "false"))
        self.assertEqual(lines["affected"], "core,leaf")
        self.assertEqual(lines["root-build"], "false")

    def test_change_in_leaf_reaches_leaf_alone(self):
        self.change_and_commit("leaf/leaf.zig")
        lines = self.reached(self.first_commit)
        self.assertEqual((lines["core"], lines["leaf"], lines["alone"]), ("false", "true", "false"))
        self.assertEqual(lines["affected"], "leaf")

    def test_nothing_reached_prints_an_empty_list(self):
        self.change_and_commit("notes.txt")
        lines = self.reached(self.first_commit)
        self.assertEqual(lines["affected"], "")
        self.assertEqual(lines["root-build"], "false")

    def test_change_to_the_roots_build_sets_root_build(self):
        self.change_and_commit("build.zig")
        lines = self.reached(self.first_commit)
        self.assertEqual(lines["root-build"], "true")
        self.assertEqual(lines["affected"], "")

    def test_empty_base_reaches_every_package(self):
        lines = self.reached("")
        self.assertEqual(lines["affected"], "alone,core,leaf")
        self.assertEqual(lines["root-build"], "true")

    def test_base_that_is_no_commit_reaches_every_package(self):
        lines = self.reached(NO_COMMIT)
        self.assertEqual(lines["affected"], "alone,core,leaf")
        self.assertEqual(lines["root-build"], "true")

    def test_change_to_the_workflow_reaches_every_package(self):
        self.change_and_commit(".github/workflows/ci.yml")
        lines = self.reached(self.first_commit)
        self.assertEqual(lines["affected"], "alone,core,leaf")
        self.assertEqual(lines["root-build"], "true")

    def test_list_prints_the_reached_ones_comma_separated(self):
        self.change_and_commit("core/core.zig")
        lines = self.reached(self.first_commit, "--list", "some=alone,leaf,core", "--list", "none=alone")
        self.assertEqual(lines["some"], "leaf,core")
        self.assertEqual(lines["none"], "")

    def test_list_fails_on_a_name_that_is_no_package(self):
        completed, _ = run_script(self.directory, self.first_commit, "--list", "some=core,missing")
        self.assertNotEqual(completed.returncode, 0)
        self.assertIn("missing", completed.stderr)

    def test_working_tree_sees_an_uncommitted_change(self):
        write(self.directory, "leaf/leaf.zig", "// edited\n")
        lines = self.reached("HEAD", "--working-tree")
        self.assertEqual(lines["affected"], "leaf")

    def test_working_tree_sees_an_untracked_file(self):
        write(self.directory, "alone/new.zig", "// new\n")
        lines = self.reached("HEAD", "--working-tree")
        self.assertEqual(lines["affected"], "alone")

    def test_without_the_flag_the_working_tree_is_ignored(self):
        write(self.directory, "alone/new.zig", "// new\n")
        lines = self.reached("HEAD")
        self.assertEqual(lines["affected"], "")

    def test_head_and_working_tree_together_are_an_error(self):
        completed, _ = run_script(self.directory, "HEAD", "--head", "HEAD", "--working-tree")
        self.assertNotEqual(completed.returncode, 0)

    def test_head_compares_with_that_commit(self):
        self.change_and_commit("alone/alone.zig")
        self.change_and_commit("leaf/leaf.zig")
        lines = self.reached(self.first_commit, "--head", "HEAD~1")
        self.assertEqual(lines["affected"], "alone")


class EveryPackageHasAJob(unittest.TestCase):
    def test_every_package_of_this_repository_is_named_by_the_workflow(self):
        workflow_text = (REPOSITORY_ROOT / ".github/workflows/ci.yml").read_text()
        manifests = git(REPOSITORY_ROOT, "ls-files", "*/build.zig.zon").split()
        directories = sorted(str(pathlib.PurePosixPath(manifest).parent) for manifest in manifests)
        self.assertGreater(len(directories), 10)
        self.assertEqual(packages_without_a_job(workflow_text, directories), [])

    def test_a_package_the_workflow_does_not_name_is_found(self):
        workflow_text = (
            "core: ${{ steps.affected.outputs.core }}\n"
            'run: python3 affected_packages.py "$BASE" --list some=text/glyphs,themes --list more=gpu\n'
        )
        directories = ["core", "draw", "text/glyphs", "themes", "gpu", "renderers/cpu"]
        self.assertEqual(packages_without_a_job(workflow_text, directories), ["draw", "renderers/cpu"])


class PushListsAndFullMatrixAgree(unittest.TestCase):
    def test_every_package_a_push_lists_is_in_the_full_matrix(self):
        push_workflow_text = (REPOSITORY_ROOT / ".github/workflows/ci.yml").read_text()
        full_workflow_text = (REPOSITORY_ROOT / ".github/workflows/full.yml").read_text()
        listed_by_push = packages_of_push_lists(push_workflow_text)
        self.assertGreater(len(listed_by_push), 10)
        self.assertEqual(sorted(listed_by_push - packages_of_full_matrix(full_workflow_text)), [])

    def test_a_package_missing_from_the_full_matrix_is_found(self):
        push_workflow_text = (
            'run: python3 affected_packages.py "$BASE" \\\n'
            "  --list packages-tour=apps/tour \\\n"
            "  --list packages-small=gpu,themes \\\n"
            "  --list other=renderers/cpu\n"
        )
        full_workflow_text = "      matrix:\n        package:\n          - apps/tour\n          - gpu\n        leg: [tests]\n"
        missing = packages_of_push_lists(push_workflow_text) - packages_of_full_matrix(full_workflow_text)
        self.assertEqual(sorted(missing), ["themes"])

    def test_every_package_with_a_job_of_its_own_is_run_by_the_full_workflow(self):
        push_workflow_text = (REPOSITORY_ROOT / ".github/workflows/ci.yml").read_text()
        full_workflow_text = (REPOSITORY_ROOT / ".github/workflows/full.yml").read_text()
        manifests = git(REPOSITORY_ROOT, "ls-files", "*/build.zig.zon").split()
        directories = sorted(str(pathlib.PurePosixPath(manifest).parent) for manifest in manifests)
        own_job = packages_with_a_job_of_their_own(push_workflow_text, directories)
        self.assertGreater(len(own_job), 5)
        self.assertEqual(sorted(own_job - packages_run_by_full_workflow(full_workflow_text)), [])

    def test_a_package_with_a_job_of_its_own_missing_from_the_full_workflow_is_found(self):
        push_workflow_text = (
            "jobs:\n  changes:\n    outputs:\n      base: x\n      core: x\n"
            "      renderers-terminal: x\n      hosts-native: x\n    steps:\n"
        )
        full_workflow_text = (
            "      matrix:\n        package:\n          - draw\n        leg: [tests]\n"
            "    defaults:\n      run:\n        working-directory: hosts/native\n"
        )
        directories = ["core", "draw", "hosts/native", "renderers/terminal"]
        own_job = packages_with_a_job_of_their_own(push_workflow_text, directories)
        self.assertEqual(sorted(own_job - packages_run_by_full_workflow(full_workflow_text)), ["core", "renderers/terminal"])


if __name__ == "__main__":
    unittest.main()
