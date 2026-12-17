#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Validate repository-local Markdown paths and GitHub-style heading anchors."""

from __future__ import annotations

import re
import sys
from pathlib import Path
from urllib.parse import unquote


REPO_ROOT = Path(__file__).resolve().parents[2]
MARKDOWN_SUFFIXES = {".md", ".markdown"}
EXTERNAL_SCHEME = re.compile(r"^[a-z][a-z0-9+.-]*:", re.IGNORECASE)


def without_fenced_code(text: str, *, remove_inline_code: bool = False) -> str:
    """Blank code fences while preserving line numbers."""
    output: list[str] = []
    fence: str | None = None

    for line in text.splitlines():
        match = re.match(r"^\s*(```+|~~~+)", line)
        if match:
            marker = match.group(1)[0]
            if fence is None:
                fence = marker
            elif fence == marker:
                fence = None
            output.append("")
        elif fence is not None:
            output.append("")
        elif remove_inline_code:
            output.append(re.sub(r"`[^`]*`", "", line))
        else:
            output.append(line)

    return "\n".join(output)


def github_slug(heading: str) -> str:
    """Approximate GitHub's heading slugger for repository heading styles."""
    heading = re.sub(r"<[^>]+>", "", heading)
    heading = re.sub(r"!?\[([^]]*)\]\([^)]*\)", r"\1", heading)
    heading = heading.replace("`", "").replace("*", "").replace("~", "")
    heading = heading.strip().lower()
    heading = re.sub(r"[^a-z0-9_\- ]", "", heading)
    return heading.replace(" ", "-")


def markdown_anchors(path: Path) -> set[str]:
    anchors: set[str] = set()
    counts: dict[str, int] = {}
    text = without_fenced_code(path.read_text(encoding="utf-8", errors="replace"))

    for line in text.splitlines():
        heading = re.match(r"^\s{0,3}#{1,6}\s+(.+?)\s*#*\s*$", line)
        if heading:
            base = github_slug(heading.group(1))
            duplicate = counts.get(base, 0)
            counts[base] = duplicate + 1
            anchors.add(base if duplicate == 0 else f"{base}-{duplicate}")

        anchors.update(
            re.findall(r'<a\s+(?:name|id)=["\']([^"\']+)["\']', line, re.IGNORECASE)
        )

    return anchors


def link_destinations(line: str) -> list[str]:
    destinations = [
        match.group(1).strip()
        for match in re.finditer(r"!?\[[^\]]*\]\(([^)\n]+)\)", line)
    ]
    destinations.extend(
        match.group(1).strip()
        for match in re.finditer(r"^\s{0,3}\[[^]]+\]:\s*(\S+)", line)
    )
    destinations.extend(
        match.group(1).strip()
        for match in re.finditer(
            r'<(?:a|img)[^>]+(?:href|src)=["\']([^"\']+)', line, re.IGNORECASE
        )
    )
    return destinations


def normalize_destination(raw: str) -> str:
    if raw.startswith("<") and ">" in raw:
        return raw[1 : raw.index(">")]
    return re.split(r"\s+[\"\']", raw, maxsplit=1)[0]


def main() -> int:
    broken_paths: list[tuple[Path, int, str]] = []
    broken_anchors: list[tuple[Path, int, str]] = []
    anchor_cache: dict[Path, set[str]] = {}
    documents = sorted(REPO_ROOT.rglob("*.md"))

    for document in documents:
        text = without_fenced_code(
            document.read_text(encoding="utf-8", errors="replace"),
            remove_inline_code=True,
        )
        for line_number, line in enumerate(text.splitlines(), start=1):
            for raw_destination in link_destinations(line):
                destination = normalize_destination(raw_destination)
                if not destination or EXTERNAL_SCHEME.match(destination):
                    continue

                path_text, separator, fragment = destination.partition("#")
                path_text = unquote(path_text.split("?", maxsplit=1)[0])
                target = document if not path_text else (document.parent / path_text).resolve()

                if path_text and not target.exists():
                    broken_paths.append((document, line_number, destination))
                    continue

                if not separator or not fragment:
                    continue

                if target.is_dir():
                    target = next(
                        (
                            target / name
                            for name in ("README.md", "readme.md")
                            if (target / name).exists()
                        ),
                        target,
                    )

                if not target.is_file() or target.suffix.lower() not in MARKDOWN_SUFFIXES:
                    continue

                anchors = anchor_cache.setdefault(target, markdown_anchors(target))
                if unquote(fragment) not in anchors:
                    broken_anchors.append((document, line_number, destination))

    for document, line_number, destination in broken_paths:
        relative = document.relative_to(REPO_ROOT)
        print(f"[FAIL] Broken Markdown path: {relative}:{line_number}: {destination}")
    for document, line_number, destination in broken_anchors:
        relative = document.relative_to(REPO_ROOT)
        print(f"[FAIL] Broken Markdown anchor: {relative}:{line_number}: {destination}")

    if broken_paths or broken_anchors:
        print(
            f"[markdown] FAILED: {len(broken_paths)} broken paths, "
            f"{len(broken_anchors)} broken anchors"
        )
        return 1

    print(f"[markdown] PASSED: {len(documents)} documents checked")
    return 0


if __name__ == "__main__":
    sys.exit(main())
