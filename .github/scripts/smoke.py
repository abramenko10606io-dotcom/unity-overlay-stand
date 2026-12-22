#!/usr/bin/env python3
"""Black-box smoke test of the release APK on an emulator, driven through adb."""
import io
import os
import re
import signal
import subprocess
import sys
import time
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw

PACKAGE = "com.dotwave.dotwave"
SHOTS = "/tmp/shots"
VARIANT = next((a.split("=")[1] for a in sys.argv if a.startswith("--variant=")), "")
results, shots = [], []
START = time.time()


def log(message):
    line = f"{int(time.time() - START):4d}s {message}"
    print(line, flush=True)
    with open("/tmp/smoke.log", "a") as file:
        file.write(line + "\n")


def adb(*args, binary=False):
    log("adb " + " ".join(args)[:90])
    out = subprocess.run(["adb", *args], capture_output=True, timeout=90).stdout
    return out if binary else out.decode("utf-8", "replace")


def shell(command):
    return adb("shell", command)


def note(name, ok, detail=""):
    results.append((name, ok, detail))
    log(f"{'PASS' if ok else 'FAIL'} {name} {detail}")


def px(value):
    return value * 2 // 3


def swipe(x1, y1, x2, y2, ms):
    shell(f"input swipe {px(x1)} {px(y1)} {px(x2)} {px(y2)} {ms}")


def screenshot(name):
    for attempt in range(4):
        try:
            png = adb("exec-out", "screencap", "-p", binary=True)
            image = Image.open(io.BytesIO(png)).convert("RGB")
            break
        except Exception as error:  # a busy software GPU returns nothing
            print(f"  screenshot retry {attempt}: {error!r}")
            time.sleep(10)
    else:
        note(f"screenshot {name}", False)
        return
    image.save(f"{SHOTS}/{len(shots) + 1:02d}-{name}.png")
    shots.append((name, image))
    montage()


def nodes():
    """Accessibility tree of the screen (Flutter semantics)."""
    shell("rm -f /sdcard/ui.xml")
    shell("uiautomator dump /sdcard/ui.xml")
    xml = shell("cat /sdcard/ui.xml 2>/dev/null")
    if not xml.startswith("<?xml"):
        return []
    return list(ET.fromstring(xml).iter("node"))


def find(text):
    for node in nodes():
        label = f"{node.get('text', '')}\n{node.get('content-desc', '')}"
        if text in label:
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.get("bounds")))
            return (x1 + x2) // 2, (y1 + y2) // 2
    return None


def tap(text, fallback=None, wait=2.0):
    point = find(text)
    if point is None:
        print(f"  '{text}' not in the accessibility tree, using fallback {fallback}")
        point = fallback and (px(fallback[0]), px(fallback[1]))
    if point is None:
        note(f"find {text}", False)
        return False
    shell(f"input tap {point[0]} {point[1]}")
    time.sleep(wait)
    return True


def session():
    """(state, position_ms) of the app's media session."""
    dump = shell("dumpsys media_session")
    block = dump[dump.find(PACKAGE) :] if PACKAGE in dump else ""
    match = re.search(r"state=PlaybackState \{state=(\w+)\(?(\d*)\)?, position=(\d+)", block)
    if not match:
        return None, 0
    return match[1], int(match[3])


def playing(state):
    return state in ("PLAYING", "3")


def stop(*_):
    raise TimeoutError("smoke test ran out of time")


def main(apk):
    signal.signal(signal.SIGTERM, stop)
    os.makedirs(SHOTS, exist_ok=True)
    shell("wm size 720x1560; wm density 293")
    # The software-rendered emulator's own launcher may hang; hide its dialogs.
    shell("settings put global hide_error_dialogs 1")
    time.sleep(30)
    shell("am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS")
    installed = adb("install", "-r", apk)
    note("install", "Success" in installed, installed.strip()[-200:])
    shell(f"pm grant {PACKAGE} android.permission.POST_NOTIFICATIONS")
    adb("logcat", "-c")
    shell(f"am start -W -n {PACKAGE}/.MainActivity")
    time.sleep(12)
    screenshot("home")
    note("app starts", PACKAGE in shell("pidof " + PACKAGE + " >/dev/null && echo " + PACKAGE))
    note("accessibility tree", find("Главная") is not None)

    tap("Neon Tide", fallback=(540, 1300), wait=5)
    screenshot("mini")
    state, first = session()
    note("playback starts", playing(state), f"state={state} position={first}")

    shell("input keyevent KEYCODE_HOME")
    time.sleep(6)
    state, _ = session()
    background = playing(state)
    services = shell(f"dumpsys activity services {PACKAGE}")
    note("foreground service", "isForeground=true" in services)
    shell("cmd statusbar expand-notifications")
    time.sleep(2.5)
    screenshot("notification")
    shell("input keyevent KEYCODE_MEDIA_PAUSE")
    time.sleep(1.5)
    state, _ = session()
    state, later = session()
    note("headset pause", not playing(state), f"state={state}")
    # Android extrapolates the position; it is only rewritten on state changes.
    note("plays in background", background and later > first + 3000, f"{first}->{later} ms")
    shell("input keyevent KEYCODE_MEDIA_PLAY")
    time.sleep(1.5)
    note("headset play", playing(session()[0]))
    shell("cmd statusbar collapse")

    shell(f"am start -W -n {PACKAGE}/.MainActivity")
    time.sleep(3)
    # uiautomator cannot dump while the progress bar keeps changing.
    shell("input keyevent KEYCODE_MEDIA_PAUSE")
    time.sleep(1.5)
    # The mini player sits above the navigation bar.
    tap("Neon Tide\n", fallback=(420, 1980), wait=3)
    if find("Другой источник") is None:
        swipe(420, 1980, 420, 500, 250)
        time.sleep(3)
    shell("input keyevent KEYCODE_MEDIA_PAUSE")
    time.sleep(2)
    screenshot("player")
    note("full player", find("Другой источник") is not None)
    shell("input keyevent KEYCODE_BACK")
    time.sleep(2)

    shell("input keyevent KEYCODE_MEDIA_PAUSE")
    tap("Поиск", fallback=(400, 2180))
    tap("Треки, плейлисты", fallback=(540, 230))
    shell("input text mira")
    time.sleep(3)
    shell("input keyevent KEYCODE_BACK")
    time.sleep(1.5)
    screenshot("search")
    note("search finds demo tracks", find("Glass Rain") is not None)

    tap("Медиатека", fallback=(680, 2180))
    screenshot("library")
    tap("Настройки", fallback=(940, 2180))
    screenshot("settings")
    for _ in range(3):
        swipe(540, 1800, 540, 500, 300)
        time.sleep(1.2)
    screenshot("appearance")

    log = adb("logcat", "-d")
    errors = [
        line for line in log.splitlines()
        if "FATAL EXCEPTION" in line or re.search(r"[EW] flutter\s*:", line)
    ]
    note("no crashes or Dart errors", not errors, " | ".join(errors[:6])[:1500])
    impeller = re.findall(r"Using the (Impeller[^\n]*)", log)
    note("renderer", True, impeller[0] if impeller else "Impeller not reported")


def montage():
    if not shots:
        return
    width, height, columns = 300, 650, 4
    rows = (len(shots) + columns - 1) // columns
    sheet = Image.new("RGB", (width * columns, height * rows), "white")
    for i, (name, image) in enumerate(shots):
        cell = image.resize((width - 6, height - 6), Image.LANCZOS)
        ImageDraw.Draw(cell).text((6, height - 20), name, fill="yellow")
        sheet.paste(cell, ((i % columns) * width + 3, (i // columns) * height + 3))
    for quality in (80, 70, 60, 50, 40, 30):
        sheet.save("/tmp/shots.jpg", quality=quality, optimize=True)
        if os.path.getsize("/tmp/shots.jpg") < 115_000:
            break


if __name__ == "__main__":
    try:
        main(sys.argv[-1])
    except Exception as error:  # reported in the summary annotation
        note("script", False, repr(error)[:300])
    finally:
        montage()
        failed = [r for r in results if not r[1]]
        summary = "%0A".join(f"{'PASS' if ok else 'FAIL'} {n} {d}" for n, ok, d in results)
        print(f"::{'error' if failed else 'notice'} title=smoke {VARIANT}::{summary}")
    sys.exit(1 if failed else 0)
