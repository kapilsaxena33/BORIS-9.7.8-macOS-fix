# BORIS 9.7.8 for macOS — with a fix for freezes and crashes during video scoring

This repository contains the **complete [BORIS](https://www.boris.unito.it) 9.7.8** (Behavioral Observation Research Interactive Software). It includes a small, unofficial fix that stops BORIS from freezing, showing repeated error dialogs, and quitting on macOS while you play and score video.

You can **download and install the whole program** (it creates a normal **BORIS** app in your Applications folder). If you already have BORIS 9.7.8, you can apply just the fix instead.

Everything is official BORIS 9.7.8 except two files (`boris/ipc_mpv.py`, `boris/core.py`): 19 lines added and 6 removed. They are explained [below](#what-the-fix-changes).

> Not affiliated with or endorsed by the BORIS authors. BORIS is © Olivier Friard and contributors and distributed under the GPL-3.0; this repository is released under the same licence.

---

## Download and install

**You need:** a Mac with [Homebrew](https://brew.sh) installed, and about 1 GB of free disk space.

### Option 1 — one command (recommended)

Open **Terminal** and paste:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/kapilsaxena33/BORIS-9.7.8-macOS-fix/main/install.sh)"
```

### Option 2 — download first, then install

1. Download **Source code (zip)** from the [latest release](https://github.com/kapilsaxena33/BORIS-9.7.8-macOS-fix/releases/latest), or use **Code → Download ZIP** on this page.
2. Unzip it, open Terminal in that folder, and run:

   ```bash
   bash install.sh
   ```

### What the installer does

1. Installs **mpv**, **FFmpeg** and **uv** with Homebrew if they are missing. BORIS on macOS plays video through mpv.
2. Gets this repository, either from the downloaded folder or from GitHub.
3. Creates a separate Python 3.12 environment in `~/boris-macos-fix-env`. It doesn't touch any other BORIS or Python you have.
4. Installs BORIS 9.7.8 with the fix and the same pinned libraries as the official release (PySide6 6.10, NumPy, pandas, SciPy, …). It then checks that the fix is in place.
5. Creates **BORIS.app** in `/Applications`, or in `~/Applications` if `/Applications` isn't writable. If a `BORIS.app` that the installer didn't make already exists, it names the new one *BORIS 9.7.8 fix.app* instead.

Then open **BORIS** from Launchpad, Spotlight or the Applications folder.

- BORIS's messages are written to `~/Library/Logs/BORIS.log`.
- If mpv, FFmpeg or the BORIS environment goes missing, the app shows a message saying what to install instead of silently failing.
- **Update or repair:** run the installer again.
- **Uninstall:** delete `BORIS.app` and the folder `~/boris-macos-fix-env`.
- **Optional settings** (environment variables): `BORIS_ENV` (environment folder), `BORIS_APPS_DIR` (where the app goes), `BORIS_REF` (branch or tag to install).

### Option 3 — into your own Python environment

```bash
uv pip install "boris-behav-obs @ https://github.com/kapilsaxena33/BORIS-9.7.8-macOS-fix/archive/main.tar.gz"
boris-behav-obs
```

The package installs as `boris-behav-obs` version `9.7.8+macosfix1`. BORIS itself still reports 9.7.8. You need mpv and FFmpeg from Homebrew.

---

## What the fix changes

On macOS, BORIS 9.7.x cannot embed mpv in its own window, so it runs in **mpv IPC mode**. mpv is started as a separate process with its own window, and BORIS talks to it over a Unix socket (`/tmp/mpvsocket`). During an observation, a timer asks mpv every 500 ms for `time-pos` and `duration` to update the position label and the video slider.

That polling had three weak points. Together they caused:
- BORIS hanging (spinning beach ball, force-quit needed);
- mpv freezing on a frame;
- a stream of *"BORIS error"* dialogs, where clicking **Abort** closes BORIS.

| # | Symptom | Cause in BORIS 9.7.8 | Fix | File |
|---|---------|----------------------|-----|------|
| 1 | BORIS and mpv freeze after a while of playing or scrubbing; BORIS has to be force-quit | `IPC_MPV.init_mpv()` starts mpv with `stdout=subprocess.PIPE, stderr=subprocess.PIPE`, but nothing ever reads those pipes. mpv keeps writing log messages to them. Once the pipe buffer is full, mpv blocks on the write, stops answering the socket, and BORIS waits for a reply that never comes. | mpv output goes to `subprocess.DEVNULL` | `ipc_mpv.py` |
| 2 | BORIS window stops responding whenever mpv is slow or stuck | `send_command()` calls `client.recv()` with no timeout, on the GUI thread, so a silent mpv blocks the whole interface. | `client.settimeout(5)` before `recv()`. A timeout is caught by the existing `except Exception` and the call returns `None`. | `ipc_mpv.py` |
| 3 | Intermittent failed reads | mpv's JSON IPC is newline-delimited, and asynchronous event messages can arrive in the same `recv()` as the reply. `json.loads()` on the whole buffer then fails with *"Extra data"*. | Parse only the first complete JSON object with `json.JSONDecoder().raw_decode()`. A decode error is logged and returns `None`. Each command sent is also logged at DEBUG level. | `ipc_mpv.py` |
| 4 | Repeated *"BORIS error"* dialogs during playback (`TypeError: unsupported operand type(s) for /: 'NoneType' and 'float'`, or `ZeroDivisionError`); **Abort** quits BORIS | Whenever a read in (2) or (3) fails, `send_command()` returns `None`. `mpv_timer_out()` then computes `time_pos / duration` for the slider without checking, raising an exception every 500 ms. BORIS's global exception hook shows an error dialog each time. | Check that position and duration are not `None` and duration is > 0 before updating the slider. Otherwise skip that one update and log a warning. The next timer tick tries again. | `core.py` |

The exact change is in [`patches/boris-9.7.8-mpv-ipc-crash-fix.patch`](patches/boris-9.7.8-mpv-ipc-crash-fix.patch), a unified diff against BORIS 9.7.8 from PyPI.

**Tested on:** Mac with Apple silicon, macOS 26 (Darwin 25.6), Python 3.12.12, PySide6 6.10.0, mpv 0.41.0 and FFmpeg from Homebrew.

## Already have BORIS 9.7.8? Apply only the fix

If BORIS 9.7.8 is installed with pip or uv in a virtual environment (for example `~/boris-env`):

```bash
bash apply_patch.sh ~/boris-env              # apply the fix
bash apply_patch.sh ~/boris-env --revert     # undo it
```

The script checks that `boris-behav-obs` 9.7.8 is installed, applies the patch, keeps the originals as `*.orig`, and checks that the patched files compile. It refuses other versions.

## Optional: BORIS-macOS 9.15 side by side

`setup/setup-boris-macos.command` is a separate helper, not part of this fix. Run it with `bash setup/setup-boris-macos.command`. It will:

1. check for Homebrew, uv, mpv/libmpv and FFmpeg;
2. install the community **[BORIS-macOS](https://github.com/dsanmiguel/BORIS-macOS) fork (9.15.0.1, by Daniel San Miguel)** at a pinned, reviewed commit (`7e51d62`) into `~/boris-macos-env`;
3. create two Finder launchers in `~/Applications`, **BORIS 9.7.8.app** (for an existing `~/boris-env`) and **BORIS-macOS 9.15.app**.

The fork plays video inside the BORIS window through libmpv instead of IPC mode, and fixes the same unread-pipe freeze in its own way.

## Known limitations

- If an mpv event message arrives **before** the reply to a command, fix 3 parses the event instead of the reply. That one reading is dropped (`None`) and the next timer tick retries. The effect is an occasional skipped slider update, not a crash.
- A reply longer than 2000 bytes (`recv(2000)`) is still truncated, as in the original. This does not happen for the `time-pos`/`duration`/`pause` queries BORIS sends during scoring.
- mpv's own messages are discarded. To debug mpv itself, temporarily change `DEVNULL` back to a log file.
- Upstream BORIS 10.x rewrote `ipc_mpv.py` with a persistent socket, buffered newline-delimited JSON parsing, timeouts and an mpv log file. Upgrading BORIS is the long-term alternative to this fix.

## Repository contents

```
boris/                                        complete BORIS 9.7.8 program (official files + the 2 fixed ones)
pyproject.toml                                package definition (boris-behav-obs 9.7.8+macosfix1, official pinned dependencies)
install.sh                                    one-step installer: mpv/FFmpeg/uv, Python environment, BORIS.app
install/boris.icns                            app icon (from the BORIS-macOS fork, GPL-3.0)
patches/boris-9.7.8-mpv-ipc-crash-fix.patch   the fix alone, as a unified diff against PyPI 9.7.8
apply_patch.sh                                applies / reverts the fix on an existing 9.7.8 install
setup/setup-boris-macos.command               optional side-by-side install of BORIS-macOS 9.15
LICENSE                                       GPL-3.0 (same as BORIS)
```

## History

- **2026-09-28** — `ipc_mpv.py` fixed (fixes 1–3). First attempt at the `core.py` guard; it had an indentation error, so BORIS would not start.
- **2026-10-09** — `core.py` guard corrected (fix 4). BORIS-macOS 9.15.0.1 installed side by side with the setup script.
- **2026-12-18** — Published: complete BORIS 9.7.8 with the fix, one-step installer and BORIS.app.

## Credits

- BORIS — Olivier Friard and Marco Gamba, University of Turin. <https://github.com/olivierfriard/BORIS>
- BORIS-macOS fork (app icon, side-by-side option) — Daniel San Miguel. <https://github.com/dsanmiguel/BORIS-macOS>
