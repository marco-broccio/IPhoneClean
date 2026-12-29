# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

A Windows app that shows what takes up space on an iPhone and copies photos and videos to a computer or external disk. iPhone comes first; macOS, Linux and Android are later. No build step and no linter.

README, UI text, identifiers and commit messages are in Italian.

## Constraints

- **Never delete files in this phase**, neither on the phone nor on the computer. That includes partial and temporary files: a failed copy stays as `.parziale`. Deletion and move features are deferred by the owner.
- **The user installs nothing** for photos and videos: only what ships with Windows (Windows PowerShell 5.1, .NET Framework compiler via `Add-Type`, Edge). Per-app space needs Apple's USB component and can only be optional.
- `.cs` files are compiled by `Add-Type` on the old .NET Framework compiler: C# 5 only (no `=>` members, `$""`, `?.`, `out var`).
- `.ps1` files stay ASCII (`piu'`, not `più`): PowerShell 5.1 misreads UTF-8 without a BOM.

## Commands

```powershell
.\IPhoneClean.cmd
```

Tests, none of which need a phone:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File app\test.ps1
```

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File prototipo\test.ps1
```

```powershell
python -B -m unittest discover -s prototipo\spazio-app
```

A single Python test (the `.ps1` suites have no per-test selection):

```powershell
cd prototipo\spazio-app; python -B -m unittest test_proto.ProtoTest.test_scan_and_categories
```

UI without a phone (also the `iphoneclean-demo` entry in `.claude/launch.json`); open `http://localhost:8735/#demo`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File app\server.ps1 -Demo -SenzaFinestra -Porta 8735 -Chiave demo
```

Demo mode creates real small files in `%TEMP%\iPhoneClean-demo` and runs them through the same scan, copy and hash code as a phone.

## Architecture

`app/server.ps1` is a single-threaded `HttpListener` on localhost serving `app/index.html` (one file, no framework) and a JSON API guarded by a per-launch key passed in the URL fragment. It reaches the phone through the Windows camera (WPD) support via the `Shell.Application` COM object.

Because the server handles one request at a time, long work is split by the client:

- The scan is one request per phone folder, which gives progress.
- Copy and content hashing are jobs: `/api/start`, then repeated `/api/step` calls of 16 MB, then `/api/stop` to cancel. Only one job exists at a time.
- Thumbnails are loaded two at a time, only when visible.

`app/trasferimento.cs` streams a shell item (`BHID_Stream`), so content can be hashed without writing anything. `Copia` copies to `.parziale`, re-reads the source to verify, then renames to a free name under `YYYY\MM`. `app/miniature.cs` gets thumbnails from the Windows shell. `server.ps1` dot-sources `prototipo/iphone.ps1` for scanning and categorization, so changes there affect the app.

Phone quirks:

- An empty storage folder means the phone is locked or not trusted.
- `ExtendedProperty` returns dates in UTC: go through `Get-ItemDate`.
- Item `Name` has no extension, and `IMG_1657.AAE` and `IMG_1657.JPG` share it: use `System.FileName`.
- Shell items are only usable in the process that enumerated them; the server keeps them in `$voci` and the client refers to files by `folder/name`.

`prototipo/spazio-app/` is a separate Python prototype (`pymobiledevice3`, GPL-3.0, so not for a distributed closed-source app) for per-app sizes through Apple's `usbmux`. It has never run against a real phone.
