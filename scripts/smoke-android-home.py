#!/usr/bin/env python3
"""Verify the signed APK's first launch and quick VPN modes, then record the home."""

import argparse
import re
import subprocess
import time
import xml.etree.ElementTree as ET
from pathlib import Path

PACKAGE = "com.polvpn.app.debug"
ACTIVITY = f"{PACKAGE}/com.arman.firefoxvpn.MainActivity"
UI_DUMP = "/data/local/tmp/amir-vpn-home.xml"
BOUNDS = re.compile(r"\[(\d+),(\d+)\]\[(\d+),(\d+)\]")
QUICK_MODES = {"All apps", "Selected apps", "Proxy"}


def adb(*args, timeout=20, check=True):
    return subprocess.run(
        ["adb", *map(str, args)],
        capture_output=True,
        timeout=timeout,
        check=check,
    )


def hierarchy():
    adb("shell", "uiautomator", "dump", UI_DUMP, check=False)
    data = adb("exec-out", "cat", UI_DUMP, check=False).stdout
    try:
        return ET.fromstring(data)
    except ET.ParseError:
        return None


def app_nodes(root):
    if root is not None:
        for node in root.iter("node"):
            if node.get("package") == PACKAGE:
                yield node


def labels(node):
    return (node.get("text", ""), node.get("content-desc", ""))


def tap(node):
    match = BOUNDS.fullmatch(node.get("bounds", ""))
    if match is None:
        raise RuntimeError("Android control has no tappable bounds")
    left, top, right, bottom = map(int, match.groups())
    adb("shell", "input", "tap", (left + right) // 2, (top + bottom) // 2)


def dismiss_launcher_anr(root):
    if root is None:
        return False
    system_nodes = [
        node for node in root.iter("node") if node.get("package") == "android"
    ]
    if not any("Quickstep isn't responding" in labels(node) for node in system_nodes):
        return False
    close = next(
        (
            node for node in system_nodes
            if node.get("resource-id") == "android:id/aerr_close"
        ),
        None,
    )
    if close is None:
        close = next((node for node in system_nodes if "Close app" in labels(node)), None)
    if close is None:
        return False
    print("Closing the unresponsive emulator launcher.")
    tap(close)
    return True


def open_home():
    deadline = time.monotonic() + 100
    started = False
    missing_modes = None
    while time.monotonic() < deadline:
        root = hierarchy()
        if dismiss_launcher_anr(root):
            started = False
            time.sleep(1)
            continue
        nodes = list(app_nodes(root))
        screen = "\n".join(value for node in nodes for value in labels(node))
        if "AMiR VPN" in screen and (
            "Disconnected" in screen or "Tap to connect" in screen
        ):
            if "share proxy" in screen.casefold():
                raise RuntimeError("Android home still displays Share Proxy")
            missing_modes = QUICK_MODES - set(screen.splitlines())
            if not missing_modes:
                return
        welcome = next((node for node in nodes if "Start" in labels(node)), None)
        if welcome is not None and not started:
            tap(welcome)
            started = True
        time.sleep(1)
    if missing_modes:
        raise RuntimeError(f"Android home did not display quick modes: {sorted(missing_modes)}")
    raise RuntimeError("Android did not display the disconnected AMiR VPN home")


def tap_label(label, scroll=False):
    deadline = time.monotonic() + 40
    while time.monotonic() < deadline:
        nodes = list(app_nodes(hierarchy()))
        for node in nodes:
            if any(label in value.splitlines() for value in labels(node)):
                tap(node)
                return
        if scroll:
            for node in nodes:
                bounds = BOUNDS.fullmatch(node.get("bounds", ""))
                if node.get("scrollable") != "true" or not bounds:
                    continue
                left, top, right, bottom = map(int, bounds.groups())
                x = (left + right) // 2
                margin = (bottom - top) // 4
                adb("shell", "input", "swipe", x, bottom - margin, x, top + margin, 400)
                break
        time.sleep(0.5)
    raise RuntimeError(f"Android did not display {label!r}")


def verify_warp_child():
    # On older Android, the Go runtime's first subprocess could kill the
    # app with SIGSYS. Exercise the app's own process creation, not adb's.
    parent = adb("shell", "pidof", PACKAGE).stdout.strip()
    if not parent.isdigit():
        raise RuntimeError("Could not identify the AMiR VPN process")
    tap_label("Settings")
    tap_label("WARP", scroll=True)
    tap_label("Test WARP", scroll=True)
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        if adb("shell", "pidof", PACKAGE, check=False).stdout.strip() != parent:
            raise RuntimeError("AMiR VPN exited while starting WARP")
        processes = adb("shell", "ps", "-A", "-o", "PPID,ARGS").stdout.splitlines()
        for line in processes:
            fields = line.split()
            if (
                len(fields) >= 2
                and fields[0] == parent
                and fields[1].rsplit(b"/", 1)[-1] == b"libaether.so"
            ):
                print("Verified that the running app launched its packaged WARP engine.")
                return
        time.sleep(0.3)
    raise RuntimeError("The WARP test did not start a child of the AMiR VPN process")


def capture(path):
    data = adb("exec-out", "screencap", "-p").stdout
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise RuntimeError("Android screenshot is not a PNG")
    path.write_bytes(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--warp-child", action="store_true", help="exercise the app's WARP subprocess")
    parser.add_argument("apk", type=Path)
    parser.add_argument("out", type=Path)
    args = parser.parse_args()
    if not adb("get-serialno").stdout.strip().startswith(b"emulator-"):
        raise RuntimeError("Select an Android emulator")
    args.out.mkdir(parents=True, exist_ok=True)
    adb("install", "-g", "-r", args.apk, timeout=150)
    try:
        adb("shell", "am", "start", "-W", "-n", ACTIVITY, timeout=45)
        open_home()
        capture(args.out / "android-home.png")
        print("Verified the installed release APK and captured its Android home.")
        if args.warp_child:
            verify_warp_child()
    except Exception:
        capture(args.out / "android-launch-failure.png")
        root = hierarchy()
        if root is not None:
            (args.out / "android-launch-failure.xml").write_bytes(ET.tostring(root))
        log = adb("logcat", "-d", "-t", "300", check=False)
        (args.out / "android-launch.log").write_bytes(log.stdout)
        raise
    finally:
        adb("shell", "am", "force-stop", PACKAGE, check=False)
        adb("shell", "rm", "-f", UI_DUMP, check=False)


if __name__ == "__main__":
    main()
