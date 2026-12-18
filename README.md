# BORIS 9.7.8 — macOS fix for freezes and crashes during video scoring

A small, unofficial patch to [BORIS](https://www.boris.unito.it) 9.7.8 (`boris-behav-obs` on PyPI) that stops BORIS from freezing, throwing repeated error dialogs, and quitting on macOS while playing and scoring video.

Only two files are changed (`boris/ipc_mpv.py`, `boris/core.py`): 19 lines added and 6 removed. Nothing else in BORIS is touched.

**Tested on:** Mac with Apple silicon, macOS 26 (Darwin 25.6), Python 3.12.12 (uv venv), PySide6 6.10.0, mpv 0.41.0 and FFmpeg from Homebrew.

> Not affiliated with or endorsed by the BORIS authors. BORIS is © Olivier Friard and contributors and is distributed under the GPL-3.0; this patch is released under the same licence.

---

## Background

On macOS, BORIS 9.7.x cannot embed mpv in its own window, so it runs in **mpv IPC mode**: mpv is started as a separate process with its own window, and BORIS talks to it over a Unix socket (`/tmp/mpvsocket`). During an observation a timer (`ipc_mpv_timer`, every 500 ms) asks mpv for `time-pos` and `duration` to update the position label and the video slider.

That polling path had three weak points. Together they produced the symptoms we saw: BORIS hanging (spinning beach ball, force-quit needed), mpv freezing on a frame, and a stream of *"BORIS error"* dialogs where clicking **Abort** closes BORIS.

## What was wrong and what was changed

| # | Symptom | Cause in BORIS 9.7.8 | Fix | File |
|---|---------|----------------------|-----|------|
| 1 | BORIS and mpv freeze after a while of playing or scrubbing; BORIS has to be force-quit | `IPC_MPV.init_mpv()` starts mpv with `stdout=subprocess.PIPE, stderr=subprocess.PIPE`, but nothing ever reads those pipes. mpv keeps writing log messages to them. Once the pipe buffer is full, mpv blocks on the write, stops answering the socket, and BORIS waits for a reply that never comes. | mpv output goes to `subprocess.DEVNULL` | `ipc_mpv.py` |
| 2 | BORIS window stops responding whenever mpv is slow or stuck | `send_command()` calls `client.recv()` with no timeout, on the GUI thread, so a silent mpv blocks the whole interface. | `client.settimeout(5)` before `recv()`. A timeout is caught by the existing `except Exception` and the call returns `None`. | `ipc_mpv.py` |
| 3 | Intermittent failed reads | mpv's JSON IPC is newline-delimited, and asynchronous event messages can arrive in the same `recv()` as the reply. `json.loads()` on the whole buffer then fails with *"Extra data"*. | Parse only the first complete JSON object with `json.JSONDecoder().raw_decode()`. A decode error is logged and returns `None`. Each command sent is also logged at DEBUG level. | `ipc_mpv.py` |
| 4 | Repeated *"BORIS error"* dialogs during playback (`TypeError: unsupported operand type(s) for /: 'NoneType' and 'float'`, or `ZeroDivisionError`); **Abort** quits BORIS | Whenever a read in (2) or (3) fails, `send_command()` returns `None`. `mpv_timer_out()` then computes `time_pos / duration` for the slider without checking, raising an exception every 500 ms. BORIS's global exception hook shows an error dialog each time. | Check that position and duration are not `None` and duration is > 0 before updating the slider. Otherwise skip that one update and log a warning. The next timer tick tries again. | `core.py` |

The full change is in [`patches/boris-9.7.8-mpv-ipc-crash-fix.patch`](patches/boris-9.7.8-mpv-ipc-crash-fix.patch).

## Installing the fix

You need an existing BORIS **9.7.8** installed with pip or uv in a virtual environment (for example `~/boris-env`). The patch is specific to 9.7.8. It will not apply to other versions, and the script refuses to run against them.

### Option A — script (recommended)

```bash
git clone https://github.com/kapilsaxena33/BORIS-9.7.8-macOS-fix.git
cd BORIS-9.7.8-macOS-fix
bash apply_patch.sh ~/boris-env     # path to your BORIS virtual environment
```

The script checks that `boris-behav-obs` 9.7.8 is installed, applies the patch, keeps the originals as `core.py.orig` and `ipc_mpv.py.orig`, and checks that the patched files compile. Running it a second time does nothing.

To undo it:

```bash
bash apply_patch.sh ~/boris-env --revert
```

### Option B — copy the patched files

Copy `patched-files/boris/core.py` and `patched-files/boris/ipc_mpv.py` over the same files in
`<your-env>/lib/python3.12/site-packages/boris/` (back up the originals first).

### Option C — apply the patch by hand

```bash
SITE=$(~/boris-env/bin/python -c "import sysconfig; print(sysconfig.get_paths()['purelib'])")
patch -p1 -b -d "$SITE" < patches/boris-9.7.8-mpv-ipc-crash-fix.patch
```

## Optional: BORIS-macOS 9.15 side by side

`setup/setup-boris-macos.command` is a separate helper, not part of the patch. Run it with `bash setup/setup-boris-macos.command`, or make it double-clickable in Finder with `chmod +x setup/setup-boris-macos.command`. It will:

1. check for Homebrew, uv, mpv/libmpv and FFmpeg;
2. install the community **[BORIS-macOS](https://github.com/dsanmiguel/BORIS-macOS) fork (9.15.0.1, by Daniel San Miguel)** at a pinned, reviewed commit (`7e51d62`) into a separate environment, `~/boris-macos-env`, leaving the patched 9.7.8 in `~/boris-env` untouched;
3. create two Finder launchers in `~/Applications`, **BORIS 9.7.8.app** and **BORIS-macOS 9.15.app**. Each one adds Homebrew to `PATH`, which Finder apps don't get by default, so mpv and FFmpeg are found. Each writes its log to `~/Library/Logs/<app name>.log`.

The fork plays video inside the BORIS window through libmpv instead of IPC mode, and fixes the same unread-pipe freeze in its own way. Having both installed lets you compare them on the same projects.

## Known limitations

- If an mpv event message arrives **before** the reply to a command, fix 3 parses the event instead of the reply. That one reading is dropped (`None`) and the next timer tick retries. The effect is an occasional skipped slider update, not a crash.
- A reply longer than 2000 bytes (`recv(2000)`) is still truncated, as in the original. This does not happen for the `time-pos`/`duration`/`pause` queries BORIS sends during scoring.
- mpv's own messages are discarded. To debug mpv itself, temporarily change `DEVNULL` back to a log file.
- Upstream BORIS 10.x rewrote `ipc_mpv.py` with a persistent socket, buffered newline-delimited JSON parsing, timeouts, and an mpv log file. Upgrading BORIS is the long-term alternative to this patch.

## Repository contents

```
README.md
LICENSE                                       GPL-3.0 (same as BORIS)
apply_patch.sh                                applies / reverts the patch on a 9.7.8 install
patches/boris-9.7.8-mpv-ipc-crash-fix.patch   the change, as a unified diff against PyPI 9.7.8
patched-files/boris/core.py                   BORIS 9.7.8 core.py with fix 4
patched-files/boris/ipc_mpv.py                BORIS 9.7.8 ipc_mpv.py with fixes 1–3
setup/setup-boris-macos.command               optional side-by-side install of BORIS-macOS 9.15 + launchers
```

## History

- **2026-09-28** — `ipc_mpv.py` patched (fixes 1–3). First attempt at the `core.py` guard; it had an indentation error, so BORIS would not start.
- **2026-10-09** — `core.py` guard corrected (fix 4). BORIS-macOS 9.15.0.1 installed side by side with the setup script.

## Credits

- BORIS — Olivier Friard and Marco Gamba, University of Turin. <https://github.com/olivierfriard/BORIS>
- BORIS-macOS fork — Daniel San Miguel. <https://github.com/dsanmiguel/BORIS-macOS>
