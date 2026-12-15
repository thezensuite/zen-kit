#!/usr/bin/env python3
"""Link multiple feature libraries in one process without starting desktop features."""
import argparse
import json
from pathlib import Path
import re
import subprocess
import tempfile


def verify(roots):
    dependencies = []
    products = []
    imports = []
    factories = []
    ids = []
    revisions = set()
    for index, path in enumerate(roots):
        root = path.resolve()
        app = json.loads((root / "ZenApp.json").read_text())
        name = app["module"]
        if not re.fullmatch(r"[A-Z][A-Za-z0-9]*Module", name):
            raise ValueError(f"Invalid module name {name}")
        ids.append(app["bundleID"])
        pins = json.loads((root / "Package.resolved").read_text())["pins"]
        pin = next(p for p in pins if p["identity"] == "zen-kit")
        revisions.add(pin["state"]["revision"])
        package = f"Feature{index}"
        dependencies.append(f'.package(name: "{package}", path: {json.dumps(str(root))})')
        products.append(f'.product(name: "{name}", package: "{package}")')
        imports.append("import " + name)
        factories.append(name + "()")
    if len(revisions) != 1 or len(ids) != len(set(ids)):
        raise ValueError("Require a single ZenKit revision and distinct application IDs")
    revision = revisions.pop()
    if not re.fullmatch("[0-9a-f]{40}", revision):
        raise ValueError("Invalid revision")
    dependencies.append(f'.package(url: "https://github.com/thezensuite/zen-kit.git", revision: "{revision}")')
    products.append('.product(name: "ZenModule", package: "zen-kit")')
    products.append('.product(name: "ZenSystem", package: "zen-kit")')
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        (root / "Package.swift").write_text(f'''// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "ModuleCheck", platforms: [.macOS(.v14)],
    dependencies: [{", ".join(dependencies)}],
    targets: [.executableTarget(name: "ModuleCheck", dependencies: [{", ".join(products)}])])
''')
        src = root / "Sources/ModuleCheck"
        src.mkdir(parents=True)
        (src / "main.swift").write_text("\n".join(imports) + f'''
import ZenModule
import ZenSystem
import Foundation
try MainActor.assumeIsolated {{
    let features: [any ZenModule] = [{", ".join(factories)}]
    let services = ZenServices(previewLogin: .off, trusted: false, updates: .unavailable)
    let host = try ZenModuleHost(modules: features, services: services)
    precondition(host.modules.map {{ $0.id }} == {json.dumps(ids)})
    for feature in features {{
        precondition(!host.isEnabled(feature.id) && host.settingsView(for: feature.id) == nil)
        print("Registered " + feature.name + " without activating it")
    }}
}}
''')
        subprocess.run(["swift", "run", "-j", "3", "ModuleCheck"], cwd=root, check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("apps", type=Path, nargs="+")
    verify(parser.parse_args().apps)
