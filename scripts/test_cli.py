"""Exercise the shipped binary through a link, without touching a user's library."""

import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

contents = Path(sys.argv[1]).resolve() / "Contents"
with tempfile.TemporaryDirectory(prefix="memento cli ") as tmp:
    root = Path(tmp)
    cli = root / "memento"
    cli.symlink_to(contents / "Helpers/memento")
    library = root / "test library.json"
    env = dict(os.environ, MEMENTO_LIBRARY=str(library))

    def run(*args, body=None, code=0):
        result = subprocess.run([cli, *args], env=env, input=body, capture_output=True)
        if result.returncode != code:
            raise RuntimeError((args, result.returncode, result.stdout, result.stderr))
        return result.stdout

    def data(*args, body=None):
        value = json.loads(run(*args, "--json", body=body))
        assert value["schemaVersion"] == 1 and value["ok"]
        return value["data"]

    assert data("skill", "show")["skill"].encode() == (
        contents / "Resources/skills/memento/SKILL.md"
    ).read_bytes()
    assert data("skill", "status")["links"]
    assert not data("status")["exists"] and not library.exists()
    body = "const café = '🪶';\r\n\n".encode()
    add = ("add", "--title", "Release review", "--format", "js", "--tag", "Quality")
    first = data(*add, body=body)
    assert first["created"] and not data(*add, body=body)["created"]
    identifier = first["item"]["id"]
    assert data("search", "Quality")["items"] == [first["item"]]
    assert data("get", identifier)["item"]["body"].encode() == body
    before = library.read_bytes()
    conflict = json.loads(run(*add, "--json", body=b"changed", code=4))
    assert conflict["error"]["code"] == "conflict" and not conflict["ok"]
    assert library.read_bytes() == before
    assert run("get", identifier, "--raw") == body
    print("Packaged CLI, skill, exact retrieval and conflict protection passed.")
