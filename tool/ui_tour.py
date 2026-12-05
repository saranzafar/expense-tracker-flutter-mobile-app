#!/usr/bin/env python3
"""UI tour driver for the Xpense Tracker Android app. Python 3 stdlib only.

Normally run through tool/ui_tour.sh, which documents usage. Everything is
found by visible label in a uiautomator dump (text first, then content-desc,
which is where Flutter puts semantics labels). Taps go to the centre of the
matched node's bounds; scrolls are swipes inside the largest scrollable node.
Nothing is a hard-coded coordinate.

A step whose target is not on screen is logged as SKIP and the tour carries
on, so the script keeps working while screens are being redesigned.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
import xml.etree.ElementTree as ET

PKG = "com.example.xpense_traker"

# Dock tabs, old shell and redesign. Whatever is present gets visited.
TAB_LABELS = ["Home", "Activity", "Records", "Groups", "Money", "Loans",
              "Projects", "Settings"]

# The central "+" in the redesigned dock. Matched on exact label first, then
# any bottom-of-screen node whose label contains "add".
PLUS_LABELS = ["Add", "New", "Add record", "New record", "Quick add",
               "Open add menu", "Create", "+"]
TRAY_LABELS = ["Expense", "Income", "Split", "Settle"]

# Labels inside a tab worth opening (segments, sheets and pushed pages). Each
# entry is one target; "A|B" means try A, else B (old and new wording). Each
# is tapped, screenshotted and backed out of. Missing ones are skipped.
IN_TAB_TARGETS = {
    "Home": ["Search", "See all", "Groups"],
    "Activity": ["Search", "Filter"],
    "Records": ["Search"],
    "Groups": ["Create group|New group|Create", "Join group|Join"],
    "Money": ["Loans", "Projects"],
    "Loans": ["Search"],
    "Projects": ["Search", "New project|Add project"],
}
# Pushed pages and sheets reachable from Settings.
SETTINGS_TARGETS = ["Account|Sign in", "Theme", "Currency", "Categories",
                    "Backup", "About"]
# Labels that reach Settings when it is not a dock tab (Home header avatar).
SETTINGS_ENTRY = ["Settings and account", "Settings", "Profile", "Account",
                  "Open settings", "Avatar"]
# One-off coaches and banners dismissed after launch so they don't cover
# the screenshots.
DISMISS = ["Got it", "Dismiss", "Not now"]

ONBOARDING = ["Skip", "Get started", "Continue"]


class Tour:
    def __init__(self, adb, serial, out, settle):
        self.adb_bin = adb
        self.serial = serial
        self.out = out
        self.settle = settle
        self.pass_dir = out
        self.counter = 0
        self.shots = 0
        self.skips = []
        self.w, self.h = self._screen_size()
        self.logf = open(os.path.join(out, "tour.log"), "a")
        # A uiautomator dump costs ~3s, so the last one is reused until an
        # action (tap, swipe, key) could have changed the screen.
        self._cache = None
        self.launch_timeout = 300

    # ---- plumbing -------------------------------------------------------
    def adb(self, *args, check=False, binary=False, timeout=60):
        cmd = [self.adb_bin, "-s", self.serial] + list(args)
        try:
                r = subprocess.run(cmd, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            self.log("WARN adb %s timed out after %ds" % (" ".join(args[:3]), timeout))
            return b"" if binary else ""
        if check and r.returncode != 0:
            raise RuntimeError("adb %s failed: %s" % (" ".join(args),
                                                     r.stderr.decode(errors="replace")))
        return r.stdout if binary else r.stdout.decode(errors="replace")

    def shell(self, cmd):
        return self.adb("shell", cmd).strip()

    def act(self, *args):
        """An adb shell input/am command that may change the screen."""
        self.dirty()
        self.adb("shell", *args)

    def log(self, msg):
        line = time.strftime("%H:%M:%S ") + msg
        print(line, flush=True)
        self.logf.write(line + "\n")
        self.logf.flush()

    def skip(self, what):
        self.skips.append("[%s] %s" % (os.path.basename(self.pass_dir), what))
        self.log("SKIP " + what)

    def _screen_size(self):
        m = re.search(r"(\d+)x(\d+)", self.shell("wm size").splitlines()[-1])
        return (int(m.group(1)), int(m.group(2))) if m else (1080, 2400)

    def wait(self, s=None):
        time.sleep(self.settle if s is None else s)

    # ---- reading the screen ---------------------------------------------
    def dirty(self):
        self._cache = None

    def dump(self, fresh=False):
        """Nodes of the current window as dicts, cached until the next
        action. Retries: uiautomator fails with 'could not get idle state'
        or 'null root node' while the app is starting or animating."""
        if self._cache is not None and not fresh:
            return self._cache
        for attempt in range(4):
            raw = self.adb("exec-out", "uiautomator", "dump", "/dev/tty")
            start = raw.find("<?xml")
            end = raw.rfind("</hierarchy>")
            if start < 0 or end < 0:
                # Fallback through a file on the device.
                self.adb("shell", "uiautomator", "dump", "/sdcard/ui_tour.xml")
                raw = self.adb("exec-out", "cat", "/sdcard/ui_tour.xml")
                start, end = raw.find("<?xml"), raw.rfind("</hierarchy>")
            if start >= 0 and end >= 0:
                try:
                    root = ET.fromstring(raw[start:end + len("</hierarchy>")])
                    nodes = [self._node(n) for n in root.iter("node")]
                    if self._system_dialog(nodes):
                        continue
                    self._cache = nodes
                    return self._cache
                except ET.ParseError:
                    pass
            time.sleep(0.6 * (attempt + 1))
        self.log("WARN uiautomator dump failed")
        return []

    @staticmethod
    def _node(n):
        b = [int(x) for x in re.findall(r"-?\d+", n.get("bounds", "[0,0][0,0]"))]
        return {
            "text": (n.get("text") or "").strip(),
            "desc": (n.get("content-desc") or "").strip(),
            "pkg": n.get("package", ""),
            "cls": n.get("class", ""),
            "clickable": n.get("clickable") == "true",
            "scrollable": n.get("scrollable") == "true",
            "bounds": b,
        }

    def labels(self, nodes=None):
        nodes = self.dump() if nodes is None else nodes
        out = []
        for n in nodes:
            for s in (n["text"], n["desc"]):
                if s:
                    out.append(s.replace("\n", " | "))
        return out

    def _visible(self, n):
        x1, y1, x2, y2 = n["bounds"]
        return x2 - x1 > 4 and y2 - y1 > 4 and y1 < self.h and x1 < self.w

    def find(self, label, nodes=None, region=None, partial=False):
        """Best node for a visible label, or None.

        Order: exact text, exact content-desc, a line of a multi-line
        content-desc (Flutter merges e.g. 'Groups\nTab 3 of 5'), then, when
        partial, a prefix match. region: 'bottom' / 'top' restricts to the
        lowest / highest fifth of the screen and picks the extreme match.
        """
        nodes = self.dump() if nodes is None else nodes
        want = label.strip().lower()
        tiers = [[], [], [], []]
        for n in nodes:
            if not self._visible(n):
                continue
            t, d = n["text"].lower(), n["desc"].lower()
            if t == want:
                tiers[0].append(n)
            elif d == want:
                tiers[1].append(n)
            elif want in [ln.strip() for ln in d.split("\n")]:
                tiers[2].append(n)
            elif partial and (t.startswith(want) or d.startswith(want)):
                tiers[3].append(n)
        for tier in tiers:
            cands = [n for n in tier if self._in_region(n, region)]
            if cands:
                if region == "bottom":
                    return max(cands, key=lambda n: n["bounds"][1])
                if region == "top":
                    return min(cands, key=lambda n: n["bounds"][1])
                # Prefer clickable, then the smallest (most specific) node.
                return min(cands, key=lambda n: (not n["clickable"], self._area(n)))
        return None

    def _in_region(self, n, region):
        cy = (n["bounds"][1] + n["bounds"][3]) / 2
        if region == "bottom":
            return cy > self.h * 0.8
        if region == "top":
            return cy < self.h * 0.2
        if region == "mid":  # anything above the dock
            return cy < self.h * 0.85
        return True

    @staticmethod
    def _area(n):
        x1, y1, x2, y2 = n["bounds"]
        return (x2 - x1) * (y2 - y1)

    def _clickable_for(self, n):
        """A label node that is not itself clickable is tapped through the
        smallest clickable node containing its centre (its row or button)."""
        if n["clickable"] or not self._cache:
            return n
        x1, y1, x2, y2 = n["bounds"]
        cx, cy = (x1 + x2) // 2, (y1 + y2) // 2
        hits = [c for c in self._cache if c["clickable"] and
                c["bounds"][0] <= cx <= c["bounds"][2] and
                c["bounds"][1] <= cy <= c["bounds"][3]]
        return min(hits, key=self._area) if hits else n

    def app_in_front(self, nodes=None):
        """Asks the activity manager, not the dump: a failed dump is empty
        and would otherwise read as 'the app went away'."""
        out = self.shell("dumpsys activity activities | grep -m1 topResumedActivity")
        return PKG in out

    def _system_dialog(self, nodes):
        """A debug build on a busy emulator trips the ANR dialog. Answer
        'Wait' so the tour carries on instead of the app being killed."""
        for n in nodes:
            if "isn't responding" in n["text"] or "isn't responding" in n["desc"]:
                wait = next((c for c in nodes if c["text"] == "Wait"), None)
                if wait:
                    self.log("ANR dialog: tapping Wait")
                    x1, y1, x2, y2 = wait["bounds"]
                    self.act("input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
                    time.sleep(2)
                    return True
        return False

    # ---- acting -----------------------------------------------------------
    def tap_node(self, n):
        n = self._clickable_for(n)
        x1, y1, x2, y2 = n["bounds"]
        self.act("input", "tap", str((x1 + x2) // 2), str((y1 + y2) // 2))
        self.wait()

    def tap(self, label, region=None, partial=False, quiet=False, nodes=None):
        """Tap by visible label. Returns True when tapped, logs SKIP otherwise."""
        for _ in range(2):
            n = self.find(label, nodes=nodes, region=region, partial=partial)
            if n:
                self.log("tap '%s'" % label)
                self.tap_node(n)
                return True
            self.wait(0.5)
            nodes = self.dump(fresh=True)
        if not quiet:
            self.skip("'%s' not on screen" % label)
        return False

    def tap_any(self, labels, region=None, partial=False):
        nodes = self.dump()
        for label in labels:
            n = self.find(label, nodes=nodes, region=region, partial=partial)
            if n:
                self.log("tap '%s'" % label)
                self.tap_node(n)
                return label
        return None

    def back(self):
        self.act("input", "keyevent", "KEYCODE_BACK")
        self.wait()

    def type_text(self, s):
        # input text needs spaces as %s; quote for the device shell.
        self.act("input", "text", "'%s'" % s.replace(" ", "%s"))
        self.wait(0.4)

    def _scroll_box(self):
        boxes = [n for n in self.dump() if n["scrollable"] and self._visible(n)]
        if boxes:
            b = max(boxes, key=self._area)["bounds"]
            return b
        # Fallback: the screen itself, minus status bar and dock.
        return [0, int(self.h * 0.15), self.w, int(self.h * 0.8)]

    def scroll(self, direction="down"):
        x1, y1, x2, y2 = self._scroll_box()
        cx = (x1 + x2) // 2
        lo, hi = y1 + int((y2 - y1) * 0.25), y1 + int((y2 - y1) * 0.8)
        a, b = (hi, lo) if direction == "down" else (lo, hi)
        self.act("input", "swipe", str(cx), str(a), str(cx), str(b), "350")
        self.wait()

    def scroll_to_top(self, flings=3):
        """Fast flings up. No dumps in between: each would cost seconds and a
        fling past the top is harmless."""
        x1, y1, x2, y2 = self._scroll_box()
        cx = (x1 + x2) // 2
        for _ in range(flings):
            self.act("input", "swipe", str(cx), str(y1 + int((y2 - y1) * 0.3)),
                     str(cx), str(y1 + int((y2 - y1) * 0.9)), "80")
            time.sleep(0.3)
        self.wait()

    def scroll_to_find(self, label, max_swipes=8, partial=False):
        prev = None
        for _ in range(max_swipes + 1):
            nodes = self.dump()
            n = self.find(label, nodes=nodes, partial=partial)
            if n:
                return n
            sig = self.labels(nodes)
            if sig == prev:
                break
            prev = sig
            self.scroll("down")
        return None

    def shot(self, name):
        self.counter += 1
        slug = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
        path = os.path.join(self.pass_dir, "%02d-%s.png" % (self.counter, slug))
        png = self.adb("exec-out", "screencap", "-p", binary=True)
        with open(path, "wb") as f:
            f.write(png)
        self.shots += 1
        self.log("shot %s" % os.path.relpath(path, self.out))

    # ---- app lifecycle ----------------------------------------------------
    def launch(self, cold=True):
        """Bring the app up. cold=True restarts it; otherwise am start just
        brings the running task forward (uiMode and fontScale are in the
        manifest's configChanges, so they apply without a restart). A debug
        build on a loaded emulator can take minutes to show its first frame."""
        if cold:
            self.act("am", "force-stop", PKG)
        else:
            self.dirty()
        # 'monkey' can hang right after a configuration change, so start the
        # resolved launcher activity directly.
        act = self.shell("cmd package resolve-activity --brief " + PKG).splitlines()
        act = act[-1].strip() if act and "/" in act[-1] else PKG + "/.MainActivity"
        self.adb("shell", "am", "start", "-W", "-n", act, timeout=45)
        deadline = time.time() + self.launch_timeout
        while time.time() < deadline:
            time.sleep(1)
            nodes = self.dump(fresh=True)
            if self.app_in_front() and any(n["pkg"] == PKG and (n["text"] or n["desc"])
                                           for n in nodes):
                break
        else:
            self.log("WARN app showed no labelled UI within %ds" % self.launch_timeout)
        self.wait(1.5)
        self.through_onboarding()
        self.stable_dump()
        hit = self.tap_any(DISMISS)
        if hit:
            self.log("dismissed '%s'" % hit)

    def through_onboarding(self):
        # Skip, else page through Continue -> Get started.
        for _ in range(6):
            nodes = self.dump()
            if not self.find("Xpense Tracker", nodes=nodes) and \
                    not self.find("Get started", nodes=nodes):
                return
            hit = self.tap_any(["Skip", "Get started", "Continue"])
            if not hit:
                return
            if hit != "Continue":
                self.wait(1.5)
                return

    def ensure_root(self):
        """Back out of pushed pages until a dock tab is visible."""
        for _ in range(5):
            nodes = self.dump()
            if not self.app_in_front():
                self.log("app not in the foreground, bringing it back")
                self.launch(cold=False)
                return
            if any(self.find(t, nodes=nodes, region="bottom") for t in TAB_LABELS):
                return
            self.back()
        self.launch(cold=False)

    def stable_dump(self, tries=5):
        """Dump until two in a row agree, so entrance animations are over."""
        prev = None
        nodes = []
        for _ in range(tries):
            nodes = self.dump(fresh=True)
            sig = [(n["text"], n["desc"], tuple(n["bounds"])) for n in nodes]
            if sig and sig == prev:
                break
            prev = sig
            self.wait(0.5)
        return nodes

    def dock_tabs(self):
        nodes = self.stable_dump()
        return [t for t in TAB_LABELS if self.find(t, nodes=nodes, region="bottom")]

    def open_tab(self, tab):
        self.ensure_root()
        return self.tap(tab, region="bottom")

    def open_settings(self):
        self.ensure_root()
        if self.find("Settings", region="bottom"):
            return self.tap("Settings", region="bottom")
        self.open_tab("Home")
        hit = self.tap_any(SETTINGS_ENTRY, region="top") or \
            self.tap_any(["Settings"], region="top", partial=True)
        if not hit:
            self.skip("no way into Settings")
            return False
        return True

    # ---- tour pieces ------------------------------------------------------
    def visit_target(self, prefix, target, max_swipes=2):
        """Tap a label ("A|B" = first one present), screenshot what it
        opens. The caller backs out."""
        options = target.split("|")
        label = None
        for _ in range(max_swipes + 1):
            nodes = self.dump()
            label = next((o for o in options if self.find(o, nodes=nodes, region="mid")), None)
            if label:
                break
            before = self.labels(nodes)
            self.scroll("down")
            if self.labels() == before:
                break
        if not label:
            self.skip("%s: '%s' not found" % (prefix, target))
            return False
        before = self.labels()
        self.tap(label, region="mid")
        self.wait(0.4)
        if self.labels(self.dump(fresh=True)) == before:
            self.skip("%s: '%s' changed nothing" % (prefix, label))
            return False
        self.shot("%s-%s" % (prefix, label))
        return True

    def tour_tab(self, tab, scrolls):
        if not self.open_tab(tab):
            return
        self.wait(0.6)
        self.shot("tab-%s" % tab)
        for i in range(scrolls):
            before = self.labels()
            self.scroll("down")
            if self.labels() == before:
                break
            self.shot("tab-%s-scroll%d" % (tab, i + 1))
        self.scroll_to_top()
        for target in IN_TAB_TARGETS.get(tab, []):
            self.open_tab(tab)
            self.scroll_to_top()
            if tab == "Money":
                # Segments, not pushes. region="mid" keeps the old dock's
                # Loans / Projects tabs from matching.
                if self.tap(target, region="mid", quiet=True):
                    self.shot("tab-%s-%s" % (tab, target))
                    for i in range(scrolls):
                        self.scroll("down")
                        self.shot("tab-%s-%s-scroll%d" % (tab, target, i + 1))
                    self.scroll_to_top()
                else:
                    self.skip("Money: segment '%s' missing" % target)
                continue
            if self.visit_target("tab-%s" % tab, target):
                self.back()

    def tour_plus(self):
        self.ensure_root()
        if not self.open_plus():
            self.skip("'+' not found in the dock")
            return
        self.shot("plus-tray")
        for item in TRAY_LABELS:
            if not self.find(item):
                self.skip("tray: '%s' not shown" % item)
                continue
            self.tap(item)
            self.shot("plus-%s" % item)
            self.back()
            self.ensure_root()
            if item != TRAY_LABELS[-1] and not self.open_plus():
                return
        # Close the tray if it is still open.
        if any(self.find(i) for i in TRAY_LABELS):
            self.back()

    def open_plus(self):
        if self.tap_any(PLUS_LABELS, region="bottom"):
            return True
        for n in self.dump():
            if self._in_region(n, "bottom") and n["clickable"] and \
                    "add" in n["desc"].lower().split():
                self.log("tap '%s'" % n["desc"])
                self.tap_node(n)
                return True
        return False

    def tour_settings(self, scrolls):
        if not self.open_settings():
            return
        self.shot("settings")
        for i in range(scrolls + 2):
            before = self.labels()
            self.scroll("down")
            if self.labels() == before:
                break
            self.shot("settings-scroll%d" % (i + 1))
        for target in SETTINGS_TARGETS:
            if not self.open_settings():
                return
            if self.visit_target("settings", target, max_swipes=3):
                self.back()

    def step(self, what, fn, *args):
        """Run one tour step; an exception is logged and skipped, not fatal."""
        try:
            fn(*args)
        except Exception as e:  # noqa: BLE001 - a tour step must never end the tour
            self.skip("%s raised %s: %s" % (what, type(e).__name__, e))
            try:
                self.ensure_root()
            except Exception:  # noqa: BLE001
                pass

    def tour(self, name, scrolls):
        self.pass_dir = os.path.join(self.out, name)
        os.makedirs(self.pass_dir, exist_ok=True)
        self.counter = 0
        self.log("=== pass %s ===" % name)
        self.launch(cold=False)
        self.ensure_root()
        self.open_tab("Home")
        self.scroll_to_top()
        self.shot("launch")
        tabs = self.dock_tabs()
        self.log("dock tabs: %s" % (", ".join(tabs) or "none"))
        if not tabs:
            self.skip("no dock tabs found; labels on screen: %s" % self.labels()[:20])
        for tab in tabs:
            if tab == "Settings":
                continue
            self.step("tab " + tab, self.tour_tab, tab, scrolls)
        self.step("plus tray", self.tour_plus)
        self.step("settings", self.tour_settings, scrolls)

    # ---- setup modes ------------------------------------------------------
    def follow_system_theme(self):
        """Point the in-app theme at System so uimode drives it."""
        if not self.open_settings():
            return
        if not self.scroll_to_find("Theme", max_swipes=3):
            self.skip("Theme tile not found; relying on the app already following the system")
            return
        self.tap("Theme")
        if self.tap_any(["Follow system", "System"], partial=True):
            self.log("in-app theme follows the system")
        else:
            self.skip("no System option in the Theme picker")
            self.back()

    def seed(self):
        self.log("--- seed demo data ---")
        if not self.open_settings():
            return
        if not self.scroll_to_find("Load demo data", max_swipes=10):
            self.skip("'Load demo data' not present (release build or moved)")
            return
        self.tap("Load demo data")
        self.tap("Load")
        for _ in range(30):
            time.sleep(1)
            labels = " ".join(self.labels(self.dump(fresh=True)))
            if "Demo data loaded" in labels or "Seeding failed" in labels:
                self.log("seed: " + ("done" if "loaded" in labels else "FAILED"))
                break
        self.wait(1)

    def sign_in(self, email, mailpit):
        self.log("--- sign in as %s ---" % email)
        if not self.open_settings():
            return
        opened = False
        # Settings (account tile) or Groups (signed-out state) offer sign-in.
        if self.scroll_to_find("Sign in", max_swipes=4):
            opened = self.tap("Sign in")
        if not opened:
            self.ensure_root()
            if self.open_tab("Groups"):
                opened = bool(self.tap_any(["Sign in", "Continue with email"],
                                           region="mid", partial=True))
        if not opened:
            self.log("no 'Sign in' entry anywhere: assuming already signed in")
            self.ensure_root()
            return
        nodes = self.dump()
        if self.find("Continue with email", nodes=nodes):
            self.tap("Continue with email", nodes=nodes)
        if not any("EditText" in n["cls"] for n in self.dump()):
            self.skip("sign-in: no email field after 'Continue with email'")
            self.back()
            return
        field = next((n for n in self.dump() if "EditText" in n["cls"]), None)
        if field:
            self.tap_node(field)
        self.type_text(email)
        known = mail_ids(mailpit, email)
        if not self.tap("Send code"):
            return
        code = None
        for _ in range(30):
            time.sleep(1)
            code = latest_code(mailpit, email, known)
            if code:
                break
        if not code:
            self.skip("no code arrived at Mailpit for %s" % email)
            self.back()
            return
        self.log("code %s" % code)
        box = self.find("Verification code, 6 digits", partial=True)
        if box:
            self.tap_node(box)
        self.type_text(code)
        if self.find("Verify"):
            self.tap("Verify")
        time.sleep(3)
        if self.find("Verify", nodes=self.dump(fresh=True)):
            self.skip("sign-in did not complete: %s" % self.labels()[:10])
            self.back()
        else:
            self.log("signed in")
        self.ensure_root()


# ---- Mailpit ---------------------------------------------------------------
def _get_json(url):
    with urllib.request.urlopen(url, timeout=5) as r:
        return json.loads(r.read().decode())


def mail_ids(base, email):
    try:
        msgs = _get_json(base.rstrip("/") + "/messages?limit=200").get("messages", [])
    except Exception:
        return set()
    return {m["ID"] for m in msgs
            if any(t.get("Address", "").lower() == email.lower() for t in m.get("To", []))}


def latest_code(base, email, known):
    try:
        msgs = _get_json(base.rstrip("/") + "/messages?limit=50").get("messages", [])
    except Exception:
        return None
    for m in msgs:  # newest first
        if m["ID"] in known:
            continue
        if not any(t.get("Address", "").lower() == email.lower() for t in m.get("To", [])):
            continue
        body = _get_json(base.rstrip("/") + "/message/" + m["ID"])
        text = (body.get("Text") or "") + " " + (m.get("Snippet") or "")
        found = re.search(r"\b(\d{6})\b", text)
        if found:
            return found.group(1)
    return None


def main():
    p = argparse.ArgumentParser(description="Screenshot tour of Xpense Tracker on an emulator.")
    p.add_argument("out")
    p.add_argument("--adb", default=os.path.expanduser("~/Library/Android/sdk/platform-tools/adb"))
    p.add_argument("--serial", default="emulator-5554")
    p.add_argument("--passes", default="light,dark,light-scale")
    p.add_argument("--scrolls", type=int, default=2)
    p.add_argument("--settle", type=float, default=0.7)
    p.add_argument("--scale", default="1.3")
    p.add_argument("--seed", action="store_true")
    p.add_argument("--sign-in", action="store_true")
    p.add_argument("--email", default="ui.tour@example.com")
    p.add_argument("--mailpit", default="http://127.0.0.1:54324/api/v1")
    a = p.parse_args()

    os.makedirs(a.out, exist_ok=True)
    t = Tour(a.adb, a.serial, a.out, a.settle)
    font0 = t.shell("settings get system font_scale")
    font0 = font0 if re.match(r"^\d+(\.\d+)?$", font0) else "1.0"
    night0 = "yes" if "yes" in t.shell("cmd uimode night").lower() else "no"
    t.log("device %s %dx%d, font_scale=%s, night=%s" % (a.serial, t.w, t.h, font0, night0))
    try:
        t.launch()
        t.step("follow system theme", t.follow_system_theme)
        if a.seed:
            t.step("seed", t.seed)
        if a.sign_in:
            t.step("sign in", t.sign_in, a.email, a.mailpit)
        for name in [s.strip() for s in a.passes.split(",") if s.strip()]:
            night = "yes" if name.startswith("dark") else "no"
            scale = a.scale if "scale" in name else "1.0"
            t.shell("cmd uimode night " + night)
            t.shell("settings put system font_scale " + scale)
            time.sleep(1.5)
            t.step("pass " + name, t.tour, name, a.scrolls)
    finally:
        t.shell("settings put system font_scale " + font0)
        t.shell("cmd uimode night " + night0)
        t.log("restored font_scale=%s night=%s" % (font0, night0))
        t.log("done: %d screenshots, %d skipped steps -> %s" % (t.shots, len(t.skips), a.out))
        for s in t.skips:
            t.log("  skipped: " + s)


if __name__ == "__main__":
    sys.exit(main())
