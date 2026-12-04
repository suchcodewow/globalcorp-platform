#!/usr/bin/env python3
"""Renders the workshop lab guides in labs/ from labs/src/.

Each lab hands the attendee a complete pipeline to paste. Those pipelines are cut from the finished
one, globalcorp-retail/.harness/pipelines/retail.yaml, so a lab can never show YAML that the real
pipeline has drifted away from. A guide template marks where a pipeline goes with a line holding only

    @@pipeline <lab>@@

and this script replaces it with a fenced YAML block. Run it from anywhere, with globalcorp-retail
checked out beside this repo:

    python3 scripts/build-labs.py
"""

from pathlib import Path
import re
import sys

PLATFORM = Path(__file__).resolve().parent.parent
RETAIL = PLATFORM.parent / "globalcorp-retail" / ".harness" / "pipelines" / "retail.yaml"
SRC = PLATFORM / "labs" / "src"
OUT = PLATFORM / "labs"

STEP = re.compile(r"^        - id: (\S+)$")


def remove_step(text: str, step_id: str) -> str:
    """Drops one step, with the comment lines directly above it."""
    lines = text.split("\n")
    step = next(i for i, line in enumerate(lines) if line == f"        - id: {step_id}")
    start = step
    while start > 0 and lines[start - 1].startswith("        #"):
        start -= 1
    end = step + 1
    while end < len(lines):
        line = lines[end]
        if STEP.match(line) or line.startswith("        #"):
            break
        if line.strip() and len(line) - len(line.lstrip()) < 8:
            break
        end += 1
    return "\n".join(lines[:start] + lines[end:])


def remove_deploy(text: str) -> str:
    return text[: text.index("\n    - id: deploy\n")] + "\n"


def remove_line(text: str, line: str) -> str:
    assert line in text, line
    return text.replace(line, "", 1)


def describe(text: str, description: str) -> str:
    return re.sub(r"^  description: .*$", f"  description: {description}", text, count=1, flags=re.M)


SIGNED_ONLY = "      # Only an image this pipeline signed is deployed, and only after someone approves it.\n"


def variants(final: str) -> dict[str, str]:
    scans = ["secrets", "code_scan", "image_scan"]
    supply_chain = ["image_ref", "provenance", "sign", "sbom"]

    def without(steps: list[str], text: str) -> str:
        for step in steps:
            text = remove_step(text, step)
        return text

    lab07 = final
    lab06 = remove_step(lab07, "approve")
    lab06 = lab06.replace(SIGNED_ONLY, "      # Only an image this pipeline signed is deployed.\n", 1)
    lab05 = without(supply_chain + ["verify"], lab06)
    lab05 = remove_line(lab05, "      # Only an image this pipeline signed is deployed.\n")
    lab05 = describe(lab05, "Scan, test, build and deploy Globalcorp Retail into <project>-retail on the shared cluster.")
    lab04 = without(scans, lab05)
    lab04 = describe(lab04, "Test, build and deploy Globalcorp Retail into <project>-retail on the shared cluster.")
    lab03 = remove_deploy(lab04)
    lab03 = describe(lab03, "Test and build Globalcorp Retail, and publish its image and chart.")
    return {"lab03": lab03, "lab04": lab04, "lab05": lab05, "lab06": lab06, "lab07": lab07}


def main() -> int:
    if not RETAIL.exists():
        print(f"needs {RETAIL} (check out globalcorp-retail beside this repo)", file=sys.stderr)
        return 1

    pipelines = variants(RETAIL.read_text())
    for name, text in pipelines.items():
        assert "- id: build" in text, name

    for template in sorted(SRC.glob("*.md")):
        body = template.read_text()

        def fence(match: re.Match) -> str:
            lab = match.group(1)
            return f'```yaml title="globalcorp-retail pipeline"\n{pipelines[lab].rstrip()}\n```'

        rendered = re.sub(r"^@@pipeline (\w+)@@$", fence, body, flags=re.M)
        (OUT / template.name).write_text(rendered)
        print(f"wrote labs/{template.name}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
