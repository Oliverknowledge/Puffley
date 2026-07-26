# Widget-Extension phase — notes & verification

Follow-up to `phase-intents-api-contract.md`, which deferred the Live Activity
UI and Control Center / Lock Screen Controls "to a follow-up Widget-Extension
phase (both require a new Widget Extension target)". This phase adds that target
and those surfaces.

## What shipped

- **`PuffleyWidgets`** app-extension target (iOS 18, Swift 6), embedded in the
  app's PlugIns. Created via a scripted, reversible `xcodeproj` edit — the app
  target's compilation is byte-for-byte unchanged.
- **Live Activities:** craving-delay (Lock Screen + Dynamic Island countdown,
  equal-weight "It passed" / "I vaped") and vaping-session (elapsed + puff
  count + "Add a puff").
- **Controls (iOS 18):** Log-a-puff (never cut) and Delay-a-craving.
- **Code sharing:** the app backbone (models, stores, services, intents,
  `SharedStore`, Live Activity attributes/controller, `ResolveCravingIntent`)
  reaches the widget via an **additive** synchronized-group membership
  exception set — feature folders stay co-located; no Swift-package refactor.

## App-group container — the data-sharing crux

App and widget-extension processes must read/write the *same* SwiftData stores,
so a puff logged from a Control (widget process) is visible to the app on next
launch, and vice-versa. This is done with an App Group, not a shared file path:

- App Group id: **`group.com.puffley.Puffley`** — entitlement on **both** the
  app (`Puffley/Puffley.entitlements`) and the widget
  (`PuffleyWidgets/PuffleyWidgets.entitlements`). Keep both in sync with
  `SharedStore.appGroupID`.
- `SharedStore.containerURL` resolves to
  `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` when the
  entitlement is present, falling back to Application Support otherwise (unit
  tests, teamless hosts). Store **filenames are unchanged**, so records are
  unaffected wherever the base resolves.
- Stores routed through `SharedStore`: `PuffEntries.store`, `Sessions.store`,
  `Cravings.store`, `DailyTargets.store`. Onboarding stays on its own path
  (widgets never read it).

### Verification (simulator, iPhone 17 Pro, 2026-07-21)

The App Group resolves at runtime, proving the entitlement is honored and the
app + widget share one container:

```
$ xcrun simctl get_app_container <device> com.puffley.Puffley groups
group.com.puffley.Puffley	…/Containers/Shared/AppGroup/693358BC-1A4D-496A-B3BD-EE4F4743A8B6
```

Since `SharedStore.containerURL` points at exactly this directory, the four
stores above live in the shared container both processes can open.

Also verified: full suite **412 tests, 0 failures** (Debug); **Release build
SUCCEEDED**; app + embedded `.appex` (`NSExtensionPointIdentifier =
com.apple.widgetkit-extension`) installs and launches with no crash;
`ResolveCravingIntent` records `.resisted`/`.gaveIn` on the exact craving and
opens the app.

## Device-only / manual (not automatable in the simulator)

- The *visual* Live Activity render on a locked device.
- Adding the Controls to Control Center / the Lock Screen, and the physical
  **Action Button** press.
- **Shipping to a real device** additionally needs a signing **team** set on
  both targets so the App Group provisions (none is set today — fine for the
  simulator, where the container resolves without a profile).
