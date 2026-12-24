# ZenKit

Shared macOS controls and system services for [SwitchZen](https://github.com/thezensuite/switch-zen), [BarZen](https://github.com/thezensuite/bar-zen) and [ClipboardZen](https://github.com/thezensuite/clipboard-zen). Swift 5.10 or later, macOS 14 or later, MIT.

| Light | Dark |
| --- | --- |
| ![System in light mode](Tests/References/enabled-light.png) | ![System in dark mode](Tests/References/enabled-dark.png) |

See the [product and engineering conventions](DESIGN.md) and the [new app template](https://github.com/thezensuite/zen-template). The images above use synthetic settings.

## Integration

Pin a tested release in `Package.swift` and commit `Package.resolved`.

```swift
.package(url: "https://github.com/thezensuite/zen-kit.git", exact: "0.2.0")
```

Add `ZenUI` and `ZenSystem` as products from `zen-kit` to the executable. Link `ZenSnapshots` only to tests. The package includes the Sparkle binary dependency. Embed its framework and license in the app and set the executable's run path to `@executable_path/../Frameworks`. The template provides this packaging step.

| Module | Responsibilities |
| --- | --- |
| [ZenCompatibility](Sources/ZenCompatibility) | OS policy, live permission checks, bounded Accessibility reads and geometry |
| [ZenUI](Sources/ZenUI) | Settings window, task tabs, System form, panel appearance, status menu and keyboard conventions |
| [ZenSystem](Sources/ZenSystem) | Login Items, Accessibility settings, updater lifecycle, hotkey registration and cleanup |
| [ZenSnapshots](Sources/ZenSnapshots) | Offscreen SwiftUI rendering and visual comparisons for tests |
| [zen-icons](Sources/ZenIcons) | Generate or verify app and menu bar assets from a vector recipe |

Create one `ZenServices` per running app. Call `start()` after launch. The updater stays unavailable without an HTTPS feed and a 32-byte public key. Production apps verify the feed, bundle identifier and update before extraction. The host owns the bundle ID, feed, per-app signing key, permissions, defaults and data. The package never enrolls an app at login on its own.

```swift
ZenSettings(tabs: ZenTabs("Actions"), services: services, height: 510) { _ in
    Form { Toggle("Show labels", isOn: $showLabels) }
} footer: {
    Text("Ready").foregroundStyle(.secondary)
}
```

Pass a second title when the feature needs another tab. Supply `accessibilityHint` only for a feature that uses Accessibility. Provide the product's fallback when access is denied.

## Verification

```sh
swift test
swift test -c release
swift run ZenGallery
python3 -B Tools/test_policy.py
```

[Gallery](Tests/References) includes enabled, denied, approval-required, unavailable and error states in both appearances. The renderer makes invisible windows and uses injected services. It never reads the desktop. CI verifies the host major on macOS 15, 26 and 27. See the [compatibility policy](DESIGN.md#compatibility) for baseline selection and review. Small font-rendering differences are tolerated. Review the image diff before intentionally replacing references with `swift run ZenGallery --record`. Verify interaction and VoiceOver separately using the consuming app's E2E guide.

After `swift package resolve`, run `python3 -B Tests/verify_app.py` in consumers pinned to 0.2.0. That release hardcodes the previous package URL. Once the pinned checker supports the new URL, use `python3 -B .build/checkouts/zen-kit/Tools/verify_app.py` directly. From ZenKit, pass multiple checkout paths to `python3 -B Tools/verify_app.py` to additionally reject reused bundle IDs and update keys.

## Releasing the package

Test the candidate with all consumers using a temporary local package path. Restore the public exact dependency before committing app changes. After package CI and consumer checks pass, fast-forward the default branch and tag an immutable semantic version. Update each app and the template explicitly. Each app remains independently built and released.

[MIT license](LICENSE). Sparkle retains its own license.

## Feature modules

The ZenModule product supports a standalone shell and an embedded host using the same feature code. The 0.2.0 tag predates this product. During integration pin the full reviewed ZenKit commit in every consumer and its lockfile. Switch to a common exact version once tagged.

A feature exports an inert ZenModule descriptor with a stable application ID. Its factory creates a new ZenSession on every enable. A standalone launcher calls ZenApplication.run with one descriptor. A suite creates a ZenModuleHost on the main actor, calls startServices once, and explicitly enables chosen IDs. Present a feature through present, or use settingsView for the active session. Remove old settings views before disabling. Await disable before re-enabling and await shutdown before the application exits. Busy and duplicate activations across hosts are rejected. Keep the host alive until shutdown.

Use `zenHostedSystem(selection:hasUpdate:page:)` on an embedded settings view to append a host-owned System tab after the feature tabs. The host owns the selection and supplies the page, including its footer. Without that modifier, embedded settings still omit System. Standalone apps always use their own System page.

The host owns login items and Sparkle. A session owns its windows, monitors, timers and shortcut registrations. Release them in stop, await restoration and flush pending writes. Embedded defaults use a separate domain per host and feature. Use the context storageID for encrypted data and do not import private archives implicitly. Existing standalone apps retain their defaults and identity. The per-user lease coordinates cooperating builds. An older app launched later cannot participate in the lock.

Run the following with tracked app checkouts at matching pins. This creates a temporary Swift client, imports all libraries together and verifies inert registration. It does not open panels, start capture or operate on the menu bar.

~~~sh
python3 -B Tools/verify_modules.py ../SwitchZen ../BarZen ../ClipboardZen
~~~
