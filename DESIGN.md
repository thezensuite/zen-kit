# Zen Suite macOS conventions

## Product identity

Use one short task or familiar keyboard action followed by `Zen`. Keep the capitalization of the task. Use lowercase, hyphen-separated repository names under [thezensuite](https://github.com/thezensuite). New Zen Suite apps use `com.thezensuite.<Product>` from thezensuite.com, for example `com.thezensuite.SnapZen`. A repository move does not migrate an installed app. Keep shipped repository slugs, bundle IDs, login item identities and Sparkle keys stable. Check name availability before publishing a new app. Use English in UI, source, tests, documentation and release notes.

| Product | Repository | Primary tab | Optional tab | Mark |
| --- | --- | --- | --- | --- |
| SwitchZen | switch-zen | Switcher | Window Filters | Focused window and two side windows |
| BarZen | bar-zen | Layout | — | Panel and top bar |
| ClipboardZen | clipboard-zen | Clipboard | Privacy | Two offset sheets |

SwitchZen retains `com.thezensuite.AltTabZen`, ClipboardZen retains `com.thezensuite.CmdVZen` and BarZen retains `com.thezensuite.BarZen`. Keep the existing plugin IDs and signed feed filenames. Use the current repository for new feeds and retain GitHub redirects for deployed clients. Import old preferences once, preserve existing Sparkle signing accounts and check the bundle identifier in the signed feed. Keep existing ClipboardZen archives paired with their original Keychain service. Review login items and Accessibility on a test Mac before distributing a bundle ID change.

`ZenApp.json` records product identity, tabs, capabilities, shortcut, glyph and minimum system. The verifier compares it with the bundle and source. Release and build numbers live in `Info.plist`.

## Interaction

* Left-click opens the primary utility. A secondary click or Control-click opens product actions followed by **Settings…** and **Quit**. Keep emergency recovery reachable.
* Use the shared panel surface, slider button and 18 pt monochrome menu icon. Keep the app's position, shortcut choice, focus restoration and selection behavior local. Escape dismisses without committing. Command-comma opens Settings from a focused panel. Do not intercept it globally.
* Open Settings on the task tab for each session. Show a secondary tab only when useful. System always comes last. Use the system typeface, semantic colors, native segmented controls, grouped forms, switch toggles and SF Symbols. Use `ZenHint` for secondary copy.
* The shell is 460 pt wide with an 18 pt top inset and a 44 pt footer. Set height to fit the task. Place contextual actions or state on the left and Quit on the right. Do not put login and update switches in the footer.
* System groups launch at login and optional Accessibility. Updates groups Auto Update and Version with Check Now. Refresh on focus. Explain a missing permission with its effect and available fallback.
* Preserve each app's safety model. Leave system switching available without Accessibility. Keep the menu bar recovery shortcut available even when hiding fails. Keep clipboard capture opt-in and fall back to manual paste if the original window cannot be verified.

## Icon master

Store a recipe in `Resources/Icon.json`. The design space is 1024 × 1024 with bottom-left coordinates. A shape has an ink (`primary`, `secondary` or `cutout`), a rect (`[x, y, width, height]`) and a corner radius. Layer rounded shapes in order. Keep the symbol inside the central 590 pt square and check the silhouette at 16, 18, 32 and 128 px.

The common plate is `#18191B` with a white foreground and `#989A9E` secondary detail. Template images omit the plate and use alpha for the secondary detail. Regenerate assets from a consumer with `swift .build/checkouts/zen-kit/Sources/ZenIcons/main.swift Resources`. Append `--check` to verify the committed 1024 px app icon and 18/36 px template exports without changing them. The build creates the ICNS.

## Ownership

| Folder | Owns |
| --- | --- |
| `Sources/App` | AppKit delegation, menu wiring, window lifecycle |
| `Sources/Features` | Product views and observable state |
| `Sources/Core` | Data models and pure policies |
| `Sources/Platform` | App-specific macOS integrations |
| `Tests/CoreTests` | Policy tests and regression cases |
| `Tests/SettingsTests` and `Tests/References` | Actual product settings views with test data in light and dark modes |
| `Tests/Live` and `Tests/E2E.md` | Explicitly invoked device scenarios, cleanup and evidence |

Share code when multiple apps have the same behavior. Keep per-app data stores, event taps, hidden icon management and paste targeting in the app. Templates initialize new work. Versioned packages deliver subsequent improvements.

## Before shipping

1. Run the policy checker, unit tests in both configurations and snapshot comparisons. Investigate intentional changes with `ZEN_RECORD_SNAPSHOTS=1 swift test --filter SettingsTests` in a local review checkout, inspect the diff and rerun without recording.
2. Check the product tab, optional tab, System, light and dark modes, keyboard navigation, accessibility labels, permission denial and recovery. Report skipped live cases explicitly.
3. Build the app and verify its bundle identity, architectures, Sparkle key and feed. Sign updates locally. Keep secrets out of Git and CI. A Sparkle signature and Apple notarization serve separate purposes.
4. Release a new app version for each adopted package change. Updating the package alone cannot change an installed app.

## Compatibility

Use ZenCompatibility for shared OS facts and permission checks. Supply a ZenOSVersion to a policy test and use the real host by default. Keep SDK calls behind Swift availability checks. ZenCapability evaluates only the requirements the product declares. An explicit major allowlist rejects unknown systems before requesting access. Do not disable an entire app for a single unavailable action.

Read ZenPermissions.live.isTrusted again before destructive or focus-sensitive operations. Only explicit user actions open permission settings. ZenAX reads return nil on failed requests. Set a short per-element timeout, skip unresponsive targets and leave action-specific fallback, retry and recovery decisions to the app. Never assume an ambiguous click timed out before dispatch.

Run builds and tests on macOS 15, 26 and 27. Confirm the host version with sw_vers. macOS 14 needs separate verification where supported. Tests on a simulated version prove policy only. Test actual shortcuts, permission revocation and recovery using the product's opt-in device guide.

Keep macOS 15 references in Tests/References. Other majors use Tests/References/macos-N. CI exports synthetic renders through ZEN_SNAPSHOT_OUTPUT. When bootstrapping a new OS with no reference directory, the export reports render-only checks. Inspect both appearances before committing a matching set. A missing file in an existing set or a pixel mismatch fails the test. Never regenerate baselines automatically.
