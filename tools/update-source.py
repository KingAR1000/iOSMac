#!/usr/bin/env python3
"""
Regenerate iOSMac's AltStore/SideStore source (repo.json at the top of the repository) from
the GitHub releases:

    python3 tools/update-source.py

AltStore and SideStore compare a release's version and build number to the installed app's, so they
are read from ios/iOSMac/Info.plist as it was at the release's tag.
"""
import json
import os
import plistlib
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "repo.json")
RAW = "https://raw.githubusercontent.com/KingAR1000/iOSMac/main"
KEEP = 10

def gh(path):
    req = urllib.request.Request("https://api.github.com" + path,
                                 headers={"User-Agent": "iosmac-source", "Accept": "application/vnd.github+json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


def app_version(tag):
    """The app's version and build number at a release's tag."""
    url = f"https://raw.githubusercontent.com/KingAR1000/iOSMac/{urllib.parse.quote(tag)}/ios/iOSMac/Info.plist"
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "iosmac-source"}), timeout=30) as r:
        info = plistlib.load(r)
    return info["CFBundleShortVersionString"], info["CFBundleVersion"]


def versions():
    out = []
    for rel in gh("/repos/KingAR1000/iOSMac/releases?per_page=30"):
        if rel.get("draft") or rel.get("prerelease"):
            continue
        ipa = next((a for a in rel["assets"] if a["name"].lower().endswith(".ipa")), None)
        if not ipa:
            continue
        tag = rel["tag_name"].lstrip("vV")
        version, build = app_version(rel["tag_name"])
        out.append({
            "version": version,
            "buildVersion": build,
            "date": rel["published_at"],
            "localizedDescription": ((rel.get("body") or "").strip() or f"iOSMac {tag}.")[:4000],
            "downloadURL": ipa["browser_download_url"],
            "size": ipa["size"],
            "minOSVersion": "17.0",
        })
        if len(out) >= KEEP:
            break
    return out


FIRST_SHOTS = ["macs.png", "trackpad.png", "install.png", "ipad.jpg"]  # the order the source shows them in


def screenshots():
    folder = os.path.join(ROOT, "Screenshots")
    if not os.path.isdir(folder):
        return []
    names = [n for n in os.listdir(folder) if n.lower().endswith((".png", ".jpg", ".jpeg"))]
    names.sort(key=lambda n: (FIRST_SHOTS.index(n) if n in FIRST_SHOTS else len(FIRST_SHOTS), n))
    return [f"{RAW}/Screenshots/{n}" for n in names]


def main():
    icon = f"{RAW}/docs/icon.png"
    app = {
        "name": "iOSMac",
        "bundleIdentifier": "com.kingar1000.iosmac",
        "developerName": "KingAR1000",
        "subtitle": "macOS on your iPhone and iPad.",
        "localizedDescription": (
            "iOSMac runs macOS on iPhone and iPad with its own emulator. It downloads Apple's restore image and "
            "installs macOS right on the device, no Mac needed. Safari and Discord run, and the clipboard and a "
            "shared folder work between macOS and the device. It's emulation, so it runs slower than a real Mac. "
            "iOSMac needs JIT (StikDebug, its built-in StikJIT on iOS 26 or later, TrollStore or a jailbreak), "
            "iOS 17 or later, an A14 or M1 chip or newer, and about 43 GB free."
        ),
        "iconURL": icon,
        "tintColor": "#6848F0",
        "category": "utilities",
        "screenshots": screenshots(),
        "versions": versions(),
        "appPermissions": {
            "entitlements": [
                "get-task-allow",
                "dynamic-codesigning",
                "com.apple.developer.kernel.increased-memory-limit",
                "com.apple.developer.kernel.extended-virtual-addressing",
            ],
            "privacy": {
                "NSLocalNetworkUsageDescription": "iOSMac uses the local network to pair with this iPhone for JIT, without a computer.",
                "NSCameraUsageDescription": "iOSMac can use the volume buttons as the trackpad's mouse buttons. Receiving those presses needs the camera active; no video is recorded, saved or shown.",
            },
        },
    }
    source = {
        "name": "iOSMac",
        "identifier": "com.kingar1000.iosmac.source",
        "subtitle": "macOS on your iPhone and iPad.",
        "description": "iOSMac's own source. Add it in SideStore or AltStore to install iOSMac and get its updates.",
        "iconURL": icon,
        "website": "https://github.com/KingAR1000/iOSMac",
        "tintColor": "#6848F0",
        "featuredApps": [app["bundleIdentifier"]],
        "apps": [app],
        "news": [],
    }
    with open(OUT, "w") as f:
        f.write(json.dumps(source, indent=2) + "\n")
    print(f"wrote repo.json: iOSMac {', '.join(v['version'] for v in app['versions'])}")


if __name__ == "__main__":
    main()
