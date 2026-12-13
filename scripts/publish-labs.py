#!/usr/bin/env python3
"""Uploads the rendered lab guides in labs/ to a Workshop Orchestrator as one lab workshop.

    WO_TOKEN_FILE=~/.config/workshop-orchestrator/token python3 scripts/publish-labs.py [--publish]

The token is a Workshop Orchestrator API token (My settings -> My API tokens) belonging to a
Workshop Manager or above. It's read from $WO_TOKEN, or from the file $WO_TOKEN_FILE names
(default ~/.config/workshop-orchestrator/token), and is never printed.

The first run creates the nine guides and the workshop, as a draft unless --publish is given.
Later runs find the workshop by title and update its guides in place (matched by title), so links
already handed out keep working. Run scripts/build-labs.py first. Without --publish, a later run
leaves the workshop's published state as it is.
"""

import argparse
import json
import os
from pathlib import Path
import sys
import urllib.error
import urllib.request

PLATFORM = Path(__file__).resolve().parent.parent
LABS = PLATFORM / "labs"

WORKSHOP_SUMMARY = (
    "Take Globalcorp from source code to a scanned, signed, approved deployment on Kubernetes, "
    "one lab at a time, then deploy the whole estate."
)

GUIDES = [
    ("00-welcome.md", "Welcome to Globalcorp", "Your project, the application, and what you'll build."),
    ("01-explore.md", "Find your way around", "Your repositories, and what the organization shares with you."),
    ("02-registries.md", "Create your registries", "A Docker and a Helm registry in Harness Artifact Registry."),
    ("03-build.md", "Build and test", "A Build stage that runs Test Intelligence, then publishes the image and chart."),
    ("04-deploy.md", "Deploy to Kubernetes", "A rolling deploy into your namespace, with a smoke test and rollback."),
    ("05-shift-left.md", "Shift security left", "Secret, code and image scans, and a leaked secret stopping the build."),
    ("06-supply-chain.md", "Secure the supply chain", "Sign, attest and SBOM the image, and deploy only what's signed."),
    ("07-approval.md", "Approve before you ship", "A manual approval between the signature check and the rollout."),
    ("08-estate.md", "Deploy the whole estate", "Finance, insurance and heritage, back ends first."),
]


def token() -> str:
    value = os.environ.get("WO_TOKEN")
    if not value:
        path = Path(os.environ.get("WO_TOKEN_FILE", "~/.config/workshop-orchestrator/token")).expanduser()
        if not path.exists():
            sys.exit(f"no token: set WO_TOKEN, or put one in {path}")
        value = path.read_text().strip()
    return value


class Api:
    def __init__(self, base: str, token: str):
        self.base = base.rstrip("/")
        self.token = token

    def call(self, method: str, path: str, body: dict | None = None) -> dict:
        request = urllib.request.Request(
            self.base + path,
            method=method,
            data=None if body is None else json.dumps(body).encode(),
            headers={"Authorization": f"Bearer {self.token}", "Content-Type": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=60) as reply:
                return json.loads(reply.read() or b"{}")
        except urllib.error.HTTPError as err:
            sys.exit(f"{method} {path}: HTTP {err.code} {err.read()[:300].decode(errors='replace')}")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--title", default="Globalcorp Full Build out", help="the workshop's title")
    parser.add_argument("--base", default="https://harnessevents.io", help="the orchestrator's address")
    parser.add_argument("--publish", action="store_true", help="publish the workshop")
    args = parser.parse_args()

    api = Api(args.base, token())
    me = api.call("GET", "/api/me")
    print(f"signed in as {me.get('user', me).get('name') or 'token owner'}")

    existing = next((w for w in api.call("GET", "/api/lab-workshops")["workshops"] if w["title"] == args.title), None)
    current = {}
    if existing:
        workshop = api.call("GET", f"/api/lab-workshops/{existing['id']}")["workshop"]
        current = {g["title"]: g["id"] for g in workshop["guides"]}
        print(f"updating workshop {workshop['slug']} ({len(current)} guides)")

    ids = []
    for file, title, summary in GUIDES:
        body = (LABS / file).read_text()
        payload = {"title": title, "summary": summary, "body": body}
        if title in current:
            guide = api.call("PATCH", f"/api/lab-guides/{current[title]}", payload)["guide"]
            print(f"  updated  {guide['slug']}")
        else:
            guide = api.call("POST", "/api/lab-guides", payload)["guide"]
            print(f"  created  {guide['slug']}")
        ids.append(guide["id"])

    published = True if args.publish else bool(existing and existing.get("published"))
    payload = {"title": args.title, "summary": WORKSHOP_SUMMARY, "published": published, "guideIds": ids}
    if existing:
        workshop = api.call("PATCH", f"/api/lab-workshops/{existing['id']}", payload)["workshop"]
    else:
        workshop = api.call("POST", "/api/lab-workshops", payload)["workshop"]

    state = "published" if workshop.get("published") else "draft (visible to lab editors only)"
    print(f"workshop {args.base}/labs/{workshop['slug']}: {len(ids)} guides, {state}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
