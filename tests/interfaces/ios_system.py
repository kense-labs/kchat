#!/usr/bin/env python3
"""Run the iOS system keyboard and Files workflow on a new disposable simulator."""
import argparse
from contextlib import closing
import os
from pathlib import Path
import plistlib
import re
import secrets
import shutil
import sqlite3
import string
import subprocess
import tempfile
import time

from ios_wallet import BUNDLE, check_installed, gateway, prepare_project, profile, run, simulator


def ui_runner(work, device_id):
    # Copy only the UI target, never local Xcode user state.
    target = work / "ui"
    project = target / "Wallet.xcodeproj"
    project.mkdir(parents=True)
    source = Path(__file__).with_name("ios_wallet_ui")
    shutil.copyfile(source / "Wallet.xcodeproj/project.pbxproj", project / "project.pbxproj")
    phrase = "".join(secrets.choice(string.ascii_lowercase) for _ in range(16))
    swift = (source / "WalletTests.swift").read_text()
    if swift.count("TEST_WALLET_PHRASE") != 1 or swift.count("TEST_SIMULATOR_ID") != 1:
        raise RuntimeError("review XCTest fixture placement")
    (target / "WalletTests.swift").write_text(swift.replace("TEST_SIMULATOR_ID", device_id)
                                              .replace("TEST_WALLET_PHRASE", phrase))
    options = ["-project", project, "-scheme", "WalletUI", "-derivedDataPath", work / "derived",
               "-destination", "platform=iOS Simulator,id=" + device_id, "-parallel-testing-enabled", "NO"]
    run(["xcodebuild", "-quiet", "build-for-testing", *options], cwd=target, timeout=300)
    print("PASS isolated XCUITest build")

    def exercise(case):
        # Do not print the raw XCTest stream. It records key labels.
        print("Running XCUITest", case)
        result = subprocess.run(["xcodebuild", "test-without-building", *options,
                                 "-only-testing:WalletUI/WalletTests/test" + case],
                                cwd=target, timeout=180, stdout=subprocess.PIPE,
                                stderr=subprocess.STDOUT, text=True)
        log = result.stdout
        if result.returncode:
            errors = re.findall(r"WalletTests\.swift:(\d+): error:", log)
            raise RuntimeError(f"XCTest {case} exited {result.returncode}, assertion lines {errors}")
        if ("** TEST EXECUTE SUCCEEDED **" not in log or "Executed 1 test, with 0 failures" not in log
                or not re.search(r"Test Case .*test" + case + r".* passed", log)):
            raise RuntimeError("XCTest did not confirm exactly one passing " + case + " test")
        print("PASS XCUITest", case)

    return exercise


def expect_sessions(db, docs, total, devices, active, legacy=0):
    expected = (total, 1, devices, active, total - legacy, legacy)
    deadline = time.monotonic() + 10
    while True:
        with closing(sqlite3.connect(f"file:{db}?mode=ro", uri=True)) as con:
            row = con.execute(
                "SELECT COUNT(*), COUNT(DISTINCT user_id), COUNT(DISTINCT device_id), "
                "SUM(revoked=0), SUM(platform='ios' AND label='KChat iOS'), "
                "SUM(platform='android' AND label='KChat Android') FROM user_sessions"
            ).fetchone()
        if row == expected and (docs / "session.json").is_file() == bool(active):
            print("PASS sessions, users, devices, active, iOS, legacy", row)
            return
        if time.monotonic() >= deadline:
            raise RuntimeError(f"session lifecycle mismatch: expected {expected}, got {row}")
        time.sleep(0.2)


def one_backup(directory, pattern):
    matches = [path for path in directory.glob(pattern) if path.is_file() and not path.is_symlink()]
    if len(matches) != 1 or matches[0].stat().st_size != 148:
        raise RuntimeError("expected one 148-byte backup")
    return matches[0].read_bytes()


def wallet_record(docs):
    record, = (docs / "wallets").glob("*/key.v1")
    if record.is_symlink() or record.stat().st_size != 80:
        raise RuntimeError("expected a single encrypted device record")
    return record.parent.name.encode(), record.read_bytes()


def exercise_wallet(work, app, sim, device_id, previous=None):
    device = Path.home() / "Library/Developer/CoreSimulator/Devices" / device_id / "data"
    apps = device / "Containers/Data/Application"
    exercise = ui_runner(work, device_id)
    legacy = int(previous is not None)
    with gateway(work) as (origin, db):
        check_installed(sim, previous or app)
        docs = profile(apps, sim, origin, "ios-system-original")
        sim("launch", BUNDLE)
        exercise("Creation")
        expect_sessions(db, docs, 1, 1, 1, legacy)
        scope, record = wallet_record(docs)
        sim("terminate", BUNDLE)
        if previous:
            sim("install", app)
            check_installed(sim, app)
            docs = Path(sim("get_app_container", BUNDLE, "data")).resolve() / "Documents"
            if not docs.is_relative_to(apps.resolve()) or wallet_record(docs) != (scope, record):
                raise RuntimeError("upgrade lost the historical device wallet")
            expect_sessions(db, docs, 1, 1, 1, legacy)
        sim("launch", BUNDLE)
        exercise("Recovery")
        expect_sessions(db, docs, 1, 1, 0, legacy)
        exercise("Export")
        expect_sessions(db, docs, 2, 1, 0, legacy)
        source = one_backup(docs, "**/kchat-wallet-*.kcb")
        saved = one_backup(device / "Containers/Shared/AppGroup", "*/File Provider Storage/kchat-wallet-*.kcb")
        if source != b"KCB1" + scope + record or saved != source:
            raise RuntimeError("Save to Files changed the backup")
        print("PASS system share sheet saved exact 148 bytes outside the app")
        sim("uninstall", BUNDLE)
        sim("install", app)
        clean = profile(apps, sim, origin, "ios-system-restored")
        if any(clean.parent.rglob("*.kcb")):
            raise RuntimeError("unexpected preinstalled backup")
        sim("launch", BUNDLE)
        exercise("Pick")
        if one_backup(clean.parent / "tmp", "kmob_pick_*/*.kcb") != source:
            raise RuntimeError("picked bytes do not match the exported file")
        expect_sessions(db, clean, 2, 1, 0, legacy)
        if list((clean / "wallets").glob("*/key.v1")):
            raise RuntimeError("wrong password created a wallet")
        print("PASS cancel, reselect, same bytes and wrong password left device signed out")
        exercise("Unlock")
        expect_sessions(db, clean, 3, 2, 0, legacy)
        if wallet_record(clean) != (scope, record):
            raise RuntimeError("restored wallet does not match the original encrypted record")
        print("PASS original wallet scope and encrypted bytes preserved")


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("--migration", action="store_true", help="first sign in with KChat v0.2.28")
    args = parser.parse_args()
    print(run(["xcodebuild", "-version"]))
    with tempfile.TemporaryDirectory(prefix="kchat-ios-system-", dir="/tmp") as tmp:
        work = Path(tmp)
        previous = None
        if args.migration:
            old = work / "old"
            old.mkdir()
            previous = prepare_project(old, system_ui=True, legacy=True)
        app = prepare_project(work, system_ui=True)
        if previous:
            versions = [plistlib.loads((item / "Info.plist").read_bytes())["CFBundleShortVersionString"]
                        for item in (previous, app)]
            if versions[0] != "0.2.28" or tuple(map(int, versions[1].split("."))) <= (0, 2, 28):
                raise RuntimeError(f"unexpected migration versions {versions}")
        with simulator(work, previous or app, system_ui=True) as (sim, device_id):
            exercise_wallet(work, app, sim, device_id, previous)
    if args.migration:
        print("PASS v0.2.28 iOS app upgrade, legacy wallet login, export and restore as iOS")
    print("PASS live iOS system wallet flow, keyboard dismissal, local Files and account restoration")


if __name__ == "__main__":
    main()
