# MacTune

A native macOS health dashboard for the 2017 MacBook Air. One glance tells you
whether the machine is fine, warm, or struggling — and one click applies a fix
that is clearly marked as safe.

![MacTune](docs/dashboard.png)

## Download

[Latest release](https://github.com/pavan-sagar/MacTune/releases/latest)

- macOS 12 or newer, Intel. Built and verified on a MacBook Air 2017.
- Unzip, then open `MacTune.app`.
- The build is ad-hoc signed, not notarized. On first open, right-click the app
  and choose **Open**, or run `xattr -dr com.apple.quarantine MacTune.app`.
- Approve the administrator prompt on first launch. It lets MacTune read the
  SMC fan/temperature sensors and apply system repairs.

## What it does

- **One verdict.** Green **All good**, amber **Worth a look**, or red
  **Needs attention**, with a one-sentence explanation.
- **One recommended fix** in the header when something actually needs doing:
  cool down, free memory, or close the top safe process.
- **Up to five plain-language issues**, not a wall of process names.
- **Safety labels** on every issue: `Safe to close`, `Safe to restart`, or
  `Leave it running`. macOS-managed processes get no close button.
- **Quick fixes**: free up memory, pause Spotlight for 15 minutes, refresh a
  stale network cache. Nothing runs without a click.
- **Details** when you want the numbers: every process, CPU and memory
  breakdown, swap, temperature, fan RPM, and the full safety classification.
- A live fan tachometer and four-minute temperature chart.

## Safety

| Label | Meaning | Action |
| --- | --- | --- |
| `Safe to close` | An app or helper you started | Close, after confirmation |
| `Safe to restart` | A macOS daemon that comes back on its own | Restart, with admin approval |
| `Leave it running` | `kernel_task`, WindowServer, launchd, Spotlight's indexer, or another system process | No close button; MacTune explains the safe alternative |

`kernel_task` gets **Cool down**, not a kill. The privileged helper re-checks
the process name, owner and protected-process list before signalling anything.
Root actions require explicit confirmation.

## Build from source

Command Line Tools are enough:

```sh
make app
open build/MacTune.app
```

For Xcode 14.2: create a macOS SwiftUI app named MacTune (minimum macOS 12),
add `Sources/MacTune`, `Sources/Shared`, `Sources/CTelemetry/ctelemetry.c`, set
the bridging header to `Sources/CTelemetry/include/CTelemetry.h`, add a
`mactune-helper` command-line target with `Sources/MacTuneHelper` + the shared
sources, and copy that helper into `Contents/MacOS`.

## Preview without a password

```sh
MACTUNE_DEMO=1 build/MacTune.app/Contents/MacOS/MacTune
MACTUNE_DEMO=1 MACTUNE_DEMO_CALM=1 build/MacTune.app/Contents/MacOS/MacTune
```

## Under the hood

SwiftUI and AppKit, no Electron. CPU and memory come from Mach APIs, process
data from `libproc`, and die temperature/fan RPM from `powermetrics` running
inside a root helper. The helper is started once at launch through an
administrator prompt, listens on a user-owned Unix socket with a random token
and peer-UID check, and exposes only purge, DNS refresh, `mdutil`, guarded
process stop, and shutdown. Spotlight is always restored by a timer or when the
helper exits.

Typical dashboard overhead while live: roughly 2–5% of one core on the 2017
Air; the helper stays below 1%.

## Limits

- Fan speed is read-only; macOS does not expose fan control on this machine.
- Not sandboxed, because it needs full process visibility and a root helper.
- Access is ad-hoc signed. Sign and notarize before wider distribution.
- Sensor names vary by model; missing sensors display `—` rather than a guess.

## License

MIT. See [LICENSE](LICENSE).
