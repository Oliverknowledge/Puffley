# Verification

```
scripts/verify.sh          # the merge gate
scripts/verify.sh --ui     # also run UI tests
scripts/verify.sh --only SomeTests
```

Run this before merging anything, especially work produced by an agent. Exit 0 is green; anything else is red.

## Why a wrapper instead of `xcodebuild test`

`xcodebuild test` on this project has two infrastructure failure modes that are not defects in the code under test. Both were observed repeatedly, including on a clean checkout with no local changes:

| Class | What happens | Signature | Tests that ran |
|---|---|---|---|
| **Bootstrap** | The runner dies before any test executes. Caused by stale simulator state — notably leaving the app running on the device. | `never finished bootstrapping`, `before establishing connection` | none |
| **Load-kill** | The suite runs, all but one test passes, and one arbitrary test dies. The victim differs every run and always passes in isolation. | `Test crashed with signal kill` on a named test method | all but one |

Both produce a red build with nothing wrong. Left alone, that trains people to re-run until green — which is exactly how a genuine regression gets waved through. So the gate classifies the failure and retries **only** those two signatures, **once**, and says loudly when it does.

## What green from this script guarantees

- The app and both test targets **compiled**.
- Every test either passed, or died with one of the two signatures above **and then passed when re-run on its own**.
- No assertion failure, no crash inside a test body, and no build error was retried, suppressed or hidden.

Any real failure exits non-zero immediately, with the assertion text, and is never retried. An unreadable result bundle is treated as a failure, not a pass.

## What it does not guarantee

- **That a quarantined test is healthy.** It passed alone; it was killed under load. The gate reports it under `QUARANTINED` rather than forgiving it. If the same test is quarantined repeatedly, or the count grows, that is a real signal about suite health — the runner is closer to its limit than it was.
- Anything about UI tests unless you passed `--ui`.

## Reading the output

| Output | Meaning |
|---|---|
| `GREEN — all tests passed on the first run` | Nothing was retried. |
| `GREEN — passed after a simulator reboot` | Bootstrap class. Zero tests had run when it died, so nothing behavioural was suppressed. |
| `GREEN — with N quarantined infrastructure failure(s)` | Load-kill class. Each victim passed in isolation. Named in the output. |
| `RED — genuine failure(s)` | Assertion or in-test crash. Not retried. |
| `RED — BUILD FAILED` | Compile or signing error. Not retried. |
| `RED — xcodebuild exited N but no failure was parseable` | Unexplained. Deliberately not retried. |

## Known cause of the bootstrap class

Launching the app on the simulator (`xcrun simctl launch`) and leaving it running fights the test host. If you have been taking screenshots, terminate the app before running the gate — or just let the gate reboot for you.
