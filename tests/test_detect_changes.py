from __future__ import annotations

import importlib.util
import subprocess
from pathlib import Path

import pytest

spec = importlib.util.spec_from_file_location(
    "detect_changes", Path(__file__).resolve().parents[1] / "scripts" / "detect_changes.py"
)
dc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dc)

RULES = dc.parse_rules("tests!=.*\\.md|docs/.*\ninstall=src/.*|README\\.md\n")


@pytest.mark.parametrize(
    ("paths", "tests", "install"),
    [
        (["docs/a.puml", "CHANGELOG.md"], False, False),
        (["README.md"], False, True),
        (["config/a.toml"], True, False),
        (["CHANGELOG.md", "src/pkg/mod.py"], True, True),
        ([], False, False),
        (None, True, True),
    ],
)
def test_decide(paths: list[str] | None, tests: bool, install: bool) -> None:
    assert dc.decide(RULES, paths) == {"tests": tests, "install": install}


@pytest.mark.parametrize("text", ["", "# only a comment", "tests", "1x=a"])
def test_bad_rules_are_refused(text: str) -> None:
    with pytest.raises(ValueError):
        dc.parse_rules(text)


def git(repo: Path, *args: str) -> None:
    subprocess.run(
        ["git", "-c", "user.name=t", "-c", "user.email=t@example.invalid", "-c", "commit.gpgsign=false", *args],
        cwd=repo,
        check=True,
        capture_output=True,
    )


def test_changed_paths_lists_both_sides_of_a_move(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    git(tmp_path, "init", "-q")
    (tmp_path / "code.py").write_text("x = 1\n")
    git(tmp_path, "add", "-A")
    git(tmp_path, "commit", "-qm", "one", "--no-verify")
    git(tmp_path, "mv", "code.py", "moved.md")
    git(tmp_path, "commit", "-qm", "two", "--no-verify")
    monkeypatch.chdir(tmp_path)
    assert sorted(dc.changed_paths("HEAD~1")) == ["code.py", "moved.md"]
    assert dc.changed_paths("") is None
    assert dc.changed_paths("0" * 40) is None
