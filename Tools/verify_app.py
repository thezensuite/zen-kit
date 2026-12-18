#!/usr/bin/env python3
"""Check a consumer from a checkout of its pinned ZenKit version."""

import argparse
import base64
import json
from pathlib import Path
import plistlib
import re
import subprocess
import unicodedata

KIT = Path(__file__).resolve().parents[1]
URL = "https://github.com/thezensuite/zen-kit.git"
# The current repositories retain the original signed bundle identities.
RENAMES = {"SwitchZen": ("switch-zen", "AltTabZen"), "ClipboardZen": ("clipboard-zen", "CmdVZen")}
RESERVED = {"ZenKit", "ZenTemplate", "Zen"}
CAPABILITIES = {"login", "accessibility", "updates", "globalShortcut"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def slug(name):
    require(re.fullmatch(r"[A-Z][a-z0-9]+(?:[A-Z][a-z0-9]*)*Zen", name)
            and name not in RESERVED, "Use a task name followed by Zen")
    return re.sub(r"(?<!^)(?=[A-Z])", "-", name).lower()


def verify_update(info, app):
    key = info.get("SUPublicEDKey")
    if not key:
        require("updates" not in app["capabilities"], "Declare updates only after provisioning a signing key")
        require(not info.get("SUEnableAutomaticChecks") and not info.get("SUAutomaticallyUpdate"),
                "Turn off automatic updates until a key is present")
        return
    require("updates" in app["capabilities"], "Missing updates capability")
    require(len(base64.b64decode(key, validate=True)) == 32, "Invalid update public key")
    require(info.get("SUFeedURL") == "https://github.com/" + app["repository"] +
            "/releases/latest/download/appcast.xml", "Appcast does not match the repository")
    require(all(info.get(k) is True for k in ("SURequireSignedFeed", "SURequireFeedBundleIdentifier",
                                               "SUVerifyUpdateBeforeExtraction")), "Missing Sparkle verification")


def verify_text(root):
    paths = subprocess.check_output(["git", "ls-files", "-z"], cwd=root).decode().split("\0")
    for name in filter(None, paths):
        file = root / name
        require(not file.name.startswith(".env") and file.suffix.lower() not in {".p8", ".key", ".pem", ".p12"},
                f"Do not track signing material or environment files in {name}")
        data = file.read_bytes()
        text = "" if b"\0" in data else data.decode("utf-8")
        for line, content in enumerate([name, *text.splitlines()]):
            require(not any("HANGUL" in unicodedata.name(c, "") for c in content),
                    f"Use English in {name} (line {line or 'filename'})")


def verify_package(manifest, lock):
    revision = re.search(r'\.package\(url: "' + re.escape(URL) + r'", revision: "([a-f0-9]{40})"\)', manifest)
    if revision:
        require(any(item["identity"] == "zen-kit" and item.get("location") == URL and
                    item["state"] == {"revision": revision[1]} for item in lock["pins"]),
                "Commit the corresponding ZenKit revision")
        return revision[1]
    pin = re.search(r'\.package\(url: "' + re.escape(URL) + r'", exact: "(\d+\.\d+\.\d+)"\)', manifest)
    require(pin, "Set an exact, public ZenKit version")
    require(any(item["identity"] == "zen-kit" and item.get("location") == URL and
                item["state"].get("version") == pin[1] for item in lock["pins"]),
            "Commit the corresponding ZenKit resolution")
    return pin[1]


def verify_identity(app, info):
    product = app["product"]
    require(app["repository"].split("/")[-1] == slug(product), "Unexpected repository slug")
    if product in RENAMES:
        repo, original = RENAMES[product]
        require(app["repository"] == "thezensuite/" + repo and app["bundleID"] == "com.thezensuite." + original,
                "Keep the published repository and bundle identifier")
    require(info["CFBundleIdentifier"] == app["bundleID"] and
            info["CFBundleExecutable"] == info["CFBundleName"] == product, "Inconsistent product identity")


def verify(root):
    app = json.loads((root / "ZenApp.json").read_text())
    info = plistlib.loads((root / "Info.plist").read_bytes())
    product = app["product"]
    verify_identity(app, info)
    require(info["LSMinimumSystemVersion"] == app["minimumSystem"], "Minimum system version mismatch")
    require(app["symbol"] and set(app["capabilities"]) <= CAPABILITIES, "Review app capabilities and symbol")
    require(bool(app.get("shortcut")) == ("globalShortcut" in app["capabilities"]), "Missing shortcut policy")
    verify_update(info, app)
    for path in ["Tests/E2E.md", "Tests/CoreTests", "Tests/SettingsTests", "Tests/Live",
                 "Sources/Core", "Sources/App", "Sources/Features", "Sources/Platform", "Resources/Icon.json",
                 "build.sh", "release.py", ".github/workflows/build.yml"]:
        require((root / path).exists(), f"Missing {path}")
    require("Tests/E2E.md" in (root / "README.md").read_text(), "Link the E2E guide from the README")
    code = "\n".join(p.read_text() for p in (root / "Sources").rglob("*.swift"))
    for symbol in ("ZenSettings(", "ZenSettingsWindow.make(", "ZenStatusMenu.configure(", ".zenPanelStyle()"):
        require(symbol in code, f"Use {symbol} from ZenUI")
    require("SPUStandardUpdaterController" not in code and "SMAppService.mainApp" not in code,
            "Use ZenServices for updates and login items")
    tabs = [app["primaryTab"]]
    if app["secondaryTab"]:
        tabs.append(app["secondaryTab"])
    require(len(set(tabs)) == len(tabs) and all(t and t not in ("General", "System") for t in tabs),
            "Choose distinct, task-specific tabs")
    require("ZenTabs(" + ", ".join(json.dumps(t) for t in tabs) + ")" in code, "Tabs differ from ZenApp.json")
    require(("accessibilityHint:" in code) == ("accessibility" in app["capabilities"]), "Check Accessibility capability")
    version = verify_package((root / "Package.swift").read_text(),
                             json.loads((root / "Package.resolved").read_text()))
    verify_text(root)
    subprocess.run(["swift", str(KIT / "Sources/ZenIcons/main.swift"), str(root / "Resources"), "--check"], check=True)
    print(f"{product} uses ZenKit {version} with matching metadata and icons")
    return app, info


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apps", type=Path, nargs="*", default=[Path.cwd()])
    args = parser.parse_args()
    ids, keys = set(), set()
    for root in args.apps:
        app, info = verify(root.resolve())
        require(app["bundleID"] not in ids, "Duplicate bundle identifier")
        ids.add(app["bundleID"])
        if key := info.get("SUPublicEDKey"):
            require(key not in keys, "Use a separate update key for each app")
            keys.add(key)


if __name__ == "__main__":
    main()
