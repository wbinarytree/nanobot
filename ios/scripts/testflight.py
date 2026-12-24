#!/usr/bin/env python3
"""Archive the app and upload it to TestFlight.

Uploading ties the bundle identifier to your developer account for good: Apple
never frees it, and an app that was only on TestFlight can't be transferred. So
set your own NANOBOT_BUNDLE_ID in Config/Local.xcconfig; the script refuses the
project's placeholder.

App Store Connect must have an app record with that identifier before the first
upload, and Xcode must be signed in to the account. Uploading may register the
identifier and create a distribution certificate there.

    python3 ios/scripts/testflight.py                # archive, then upload for internal testers
    python3 ios/scripts/testflight.py --external     # for a build that outside testers may get
    python3 ios/scripts/testflight.py --archive-only # touch nothing at Apple
"""

from __future__ import annotations

import argparse
import json
import plistlib
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path

IOS = Path(__file__).resolve().parent.parent
BUILD = IOS / "build"
ARCHIVE = BUILD / "TestFlight.xcarchive"
PLACEHOLDER = "wiki.nanobot.ios"
PROJECT = ("-project", "Nanobot.xcodeproj", "-scheme", "Nanobot", "-configuration", "Release",
           "-destination", "generic/platform=iOS")


def run(*cmd: str) -> None:
    print("$", " ".join(cmd), flush=True)
    subprocess.run(cmd, cwd=IOS, check=True)


def bundle_id() -> str:
    shown = subprocess.run(["xcodebuild", *PROJECT, "-showBuildSettings", "-json"],
                           cwd=IOS, capture_output=True, check=True, text=True).stdout
    return next(each["buildSettings"]["PRODUCT_BUNDLE_IDENTIFIER"]
                for each in json.loads(shown) if each["target"] == "Nanobot")


def archive(*signing: str) -> None:
    # TestFlight takes each build number once per version, and only a higher one replaces a build.
    number = datetime.now().strftime("%Y%m%d%H%M")
    run("xcodebuild", "archive", *PROJECT, "-archivePath", str(ARCHIVE), "-quiet", *signing,
        f"CURRENT_PROJECT_VERSION={number}")


def upload(external: bool) -> None:
    options = BUILD / "TestFlightOptions.plist"
    options.write_bytes(plistlib.dumps({
        "method": "app-store-connect",
        "destination": "upload",
        "signingStyle": "automatic",
        "manageAppVersionAndBuildNumber": False,  # keep the number that was archived
        "testFlightInternalTestingOnly": not external,
    }))
    run("xcodebuild", "-exportArchive", "-archivePath", str(ARCHIVE),
        "-exportOptionsPlist", str(options), "-allowProvisioningUpdates")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--external", action="store_true", help="let the build go to outside testers after Apple's review")
    parser.add_argument("--archive-only", action="store_true", help="stop before anything reaches Apple")
    args = parser.parse_args()

    if not shutil.which("xcodegen"):
        sys.exit("XcodeGen generates the Xcode project: brew install xcodegen")
    run("xcodegen", "generate", "--quiet")
    if (identifier := bundle_id()) == PLACEHOLDER:
        sys.exit(f"{PLACEHOLDER} is the project's placeholder, and an upload would tie it to your account for good.\n"
                 "Set your own NANOBOT_BUNDLE_ID in Config/Local.xcconfig.")
    shutil.rmtree(ARCHIVE, ignore_errors=True)
    archive(*(() if args.archive_only else ("-allowProvisioningUpdates",)))

    app = plistlib.loads((ARCHIVE / "Info.plist").read_bytes())["ApplicationProperties"]
    commit = subprocess.run(["git", "describe", "--always", "--dirty"], cwd=IOS, capture_output=True, text=True).stdout.strip()
    build = f"{identifier} {app['CFBundleShortVersionString']} ({app['CFBundleVersion']}), commit {commit}"
    if args.archive_only:
        print(f"\nArchived {build} at {ARCHIVE}\n")
        return 0
    upload(args.external)
    print(f"\nUploaded {build}. App Store Connect lists it under TestFlight once Apple has processed it.\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
