# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project

A Windows app that shows what takes up space on an iPhone and copies photos and videos to a computer or external disk. iPhone comes first; macOS, Linux and Android are later. No build step and no linter.

README, UI text, identifiers and commit messages are in Italian.

## Constraints

- **Never delete on the computer**, including partial and temporary files: a failed copy stays as `.parziale`.
- **Phone deletion only through `/api/delete`**, which requires user confirmation and, for every file, a copy verified in the same session unless the user chose "Elimina" (`senzaCopia`). It is permanent. Test it in demo mode only; never delete on a connected iPhone without the owner confirming the exact file.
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

- The scan is one request per phone folder, which gives progress. `Get-CompleteMedia` recounts each folder; `leggiCartella` waits for the phone or restarts the server and retries, and folders that still fail are listed to the user, never skipped silently. Copy, delete, compare and video are blocked until the scan ends, because the scan may restart the server.
- Copy and content hashing are jobs: `/api/start`, then repeated `/api/step` calls of 16 MB, then `/api/stop` to cancel. Only one job exists at a time.
- Thumbnails are loaded two at a time, only when visible.

"Copia su PC" and "Copia su PC ed elimina" share `esegui` in the client. Copy only handles each file on its own and never calls `/api/delete`. With deletion, for each group (`gruppiCollegati`: original, edited `IMG_E` version, Live video, `.AAE`) it copies every file, then asks the server to delete the group with `app/eliminazione.cs` (`IFileOperation`). A `DeleteItem` argument typed as plain `object` crashes the process with an access violation.

`app/trasferimento.cs` streams a shell item (`BHID_Stream`), so content can be hashed without writing anything. `Copia` copies to `.parziale`, re-reads the source to verify, then renames to a free name under `YYYY\MM`. `app/miniature.cs` gets thumbnails from the Windows shell. `server.ps1` dot-sources `prototipo/iphone.ps1` for scanning and categorization, so changes there affect the app.

Releases: pushing a `vX.Y.Z` tag runs `.github/workflows/rilascio.yml`, which publishes `IPhoneClean.zip` and `IPhoneClean-Installa.exe` (`installa/crea.ps1`, the zip embedded in a C# installer) and stamps `app/versione.txt` from the tag. `IPhoneClean.cmd` starts `app/aggiorna.ps1`, which installs newer releases side by side in `versioni/` (skipped when `.git` exists) and launches the newest. The app's own window is `client/Finestra.cs` (WebView2), built by `client/crea.ps1` into the ignored `app/client/`; without it `server.ps1` falls back to Edge. A new runtime file must be inside `app/` or be added to the workflow's packaging step.

Phone quirks:

- One unreadable file (e.g. reads 0 bytes) poisons the whole server process: every later read fails or returns the previous file's data, even with new `Shell.Application` objects. A new process reads fine. So the client calls `/api/restart` (`conRipresa`), retries once, then skips the file.
- An empty storage folder means the phone is locked or not trusted.
- `ExtendedProperty` returns dates in UTC: go through `Get-ItemDate`.
- Item `Name` has no extension, and `IMG_1657.AAE` and `IMG_1657.JPG` share it: use `System.FileName`.
- Shell items are only usable in the process that enumerated them; the server keeps them in `$voci` and the client refers to files by `folder/name`.

`prototipo/spazio-app/` is a separate Python prototype (`pymobiledevice3`, GPL-3.0, so not for a distributed closed-source app) for per-app sizes through Apple's `usbmux`. It has never run against a real phone.
