#!/bin/bash
# codebase-harness-verification-route: discriminating
set -eu
cd "$(dirname "$0")/.."
python3 .ai/harness/project.py --check
python3 - <<'PY'
import os
import runpy
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class HarnessTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        # Only copy published inputs. Local editor settings can be private.
        project = Path(".ai/harness/project.py")
        config = runpy.run_path(str(project))
        files = [project, *map(Path, config["CARRIERS"])]
        files.extend(project.parent / name for name in config["CORES"])
        for row in (project.parent / "context/routes.md").read_text().splitlines():
            if "\t" in row and not row.startswith("route_id\t"):
                files.append(Path(row.split("\t")[1]))
        for source in (project.parent / "skills").glob("cbharness-*.md"):
            files.extend(Path(folder) / source.stem / "SKILL.md" for folder in config["SKILL_DIRS"])
        for path in files:
            if path.is_absolute() or ".." in path.parts or path.resolve() != Path.cwd() / path:
                self.fail(f"Unsafe fixture path: {path}")
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, target)
        self.run_project()

    def run_project(self, flag="--check", error=None):
        result = subprocess.run(
            [sys.executable, ".ai/harness/project.py", flag], cwd=self.root,
            capture_output=True, text=True
        )
        self.assertEqual(result.returncode, int(error is not None), result.stderr)
        if error:
            self.assertIn(error, result.stderr)

    def test_native_skill_local_edit(self):
        skill = self.root / ".codex/skills/cbharness-test-change/SKILL.md"
        original = skill.read_bytes()
        skill.write_bytes(original + b"stale")
        self.run_project(error="Local edits")
        self.run_project("--write", error="Local edits")
        self.assertEqual(skill.read_bytes(), original + b"stale")

    def test_native_skill_refresh(self):
        source = self.root / ".ai/harness/skills/cbharness-test-change.md"
        source.write_text(source.read_text() + "\nNew guidance\n")
        self.run_project(error="Stale instructions")
        self.run_project("--write")
        self.run_project()
        skill = self.root / ".codex/skills/cbharness-test-change/SKILL.md"
        self.assertTrue(skill.read_bytes().endswith(source.read_bytes()))

    def test_hard_link_does_not_change_another_file(self):
        skill = self.root / ".codex/skills/cbharness-test-change/SKILL.md"
        alias = self.root / "unrelated.md"
        os.link(skill, alias)
        original = alias.read_bytes()
        source = self.root / ".ai/harness/skills/cbharness-test-change.md"
        source.write_text(source.read_text() + "\nNew guidance\n")
        self.run_project("--write", error="hard-linked")
        self.assertEqual(alias.read_bytes(), original)

    def test_disabled_activation(self):
        path = self.root / ".cursor/rules/harness-core-context.mdc"
        path.write_text(path.read_text().replace("alwaysApply: true", "alwaysApply: false"))
        self.run_project(error="Unexpected activation header")

    def test_missing_leaf(self):
        (self.root / ".ai/harness/context/storage.md").unlink()
        self.run_project(error="storage.md")

    def test_preserve_local_instructions(self):
        path = self.root / "AGENTS.md"
        expected = path.read_text() + "\nLocal instructions\n"
        path.write_text(expected.replace("Swift 6", "Swift 5"))
        self.run_project(error="Stale instructions")
        self.run_project("--write")
        self.assertEqual(path.read_text(), expected)


unittest.main()
PY
