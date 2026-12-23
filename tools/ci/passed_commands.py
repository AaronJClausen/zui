"""The commands that passed on a commit's files, so a check of the same files does not run them again."""

import json

KEPT = 500


class PassedCommands:
    def __init__(self, path, tree, zig_version):
        self.path = path
        self.tree = tree
        self.zig_version = zig_version

    def _entry(self, command):
        return json.dumps([self.tree, self.zig_version, *command])

    def _entries(self):
        return self.path.read_text().splitlines() if self.path.exists() else []

    def includes(self, command):
        return self._entry(command) in self._entries()

    def add(self, command):
        entries = [*self._entries(), self._entry(command)][-KEPT:]
        replacement = self.path.with_suffix(".new")
        replacement.write_text("\n".join(entries) + "\n")
        replacement.replace(self.path)
