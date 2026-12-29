"""Prototipo iPhone: rileva il telefono, analizza foto/video e app, copia e verifica.

Non scrive e non cancella nulla sul telefono.
"""

import argparse
import asyncio
import csv
import hashlib
import os
import posixpath
import sys
from collections import defaultdict
from pathlib import Path

CHUNK = 4 * 1024 * 1024
PHOTO = {".heic", ".heif", ".jpg", ".jpeg", ".dng", ".gif", ".webp"}
VIDEO = {".mov", ".mp4", ".m4v"}
BASE_DIR = Path.home() / "iPhoneProto"


class ProtoError(Exception):
    """Errore con un messaggio pensato per l'utente."""


def human(size):
    for unit in ("B", "KB", "MB", "GB"):
        if size < 1000:
            return f"{size:.0f} {unit}" if unit == "B" else f"{size:.1f} {unit}"
        size /= 1000
    return f"{size:.1f} TB"


def categorize(name, siblings):
    """siblings: nomi in minuscolo dei file nella stessa cartella."""
    stem, ext = posixpath.splitext(name.lower())
    if ext == ".png":
        return "Screenshot/PNG"
    if ext in VIDEO:
        if ext == ".mov" and any(stem + e in siblings for e in (".heic", ".jpg", ".jpeg")):
            return "Live Photo (video)"
        return "Video"
    if ext in PHOTO:
        return "Foto"
    return "Altro"


async def scan_media(afc, root="/DCIM"):
    files, pending = [], [root]
    while pending:
        folder = pending.pop()
        names = await afc.listdir(folder)
        siblings = {n.lower() for n in names}
        for name in names:
            path = posixpath.join(folder, name)
            info = await afc.stat(path)
            if info.get("st_ifmt") == "S_IFDIR":
                pending.append(path)
                continue
            files.append(
                {
                    "path": path,
                    "size": info["st_size"],
                    "date": info["st_mtime"],
                    "category": categorize(name, siblings),
                }
            )
    return files


async def hash_remote(afc, path, size, sink=None):
    digest = hashlib.sha256()
    handle = await afc.fopen(path)
    try:
        done = 0
        while done < size:
            chunk = await afc.fread(handle, min(CHUNK, size - done))
            if not chunk:
                raise ProtoError(f"Lettura interrotta a {human(done)} di {human(size)}")
            digest.update(chunk)
            if sink:
                sink.write(chunk)
            done += len(chunk)
            print(f"\r  {done * 100 // size:3d}%  {human(done)}", end="", flush=True)
        print()
    finally:
        await afc.fclose(handle)
    return digest.hexdigest()


def hash_local(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def free_name(path):
    n, candidate = 1, path
    while candidate.exists():
        n += 1
        candidate = path.with_stem(f"{path.stem} ({n})")
    return candidate


async def copy_verified(afc, remote, dest_root):
    """Copia in dest_root/AAAA/MM e rilegge dal telefono. Non sovrascrive e non cancella."""
    info = await afc.stat(remote)
    size, date = info["st_size"], info["st_mtime"]
    folder = dest_root / f"{date:%Y}" / f"{date:%m}"
    folder.mkdir(parents=True, exist_ok=True)
    final = folder / posixpath.basename(remote)

    if final.exists() and final.stat().st_size == size:
        print("Confronto con il file esistente:")
        digest = await hash_remote(afc, remote, size)
        if hash_local(final) == digest:
            return final, digest, False

    # Se qualcosa va storto il file .part resta al suo posto.
    part = free_name(final.with_name(final.name + ".part"))
    print("Copia:")
    with open(part, "wb") as out:
        copied = await hash_remote(afc, remote, size, out)
    print("Verifica (seconda lettura dal telefono):")
    source = await hash_remote(afc, remote, size)
    if not (copied == source == hash_local(part)):
        raise ProtoError("Verifica fallita: la copia non coincide con l'originale")

    final = free_name(final)
    part.rename(final)
    os.utime(final, (date.timestamp(), date.timestamp()))
    return final, copied, True


def media_report(files, csv_path):
    by_category, by_month, by_size = defaultdict(list), defaultdict(int), defaultdict(int)
    for f in files:
        by_category[f["category"]].append(f["size"])
        by_month[f"{f['date']:%Y-%m}"] += f["size"]
        by_size[f["size"]] += 1

    print(f"\n{len(files)} file, {human(sum(f['size'] for f in files))} in DCIM\n")
    for name, sizes in sorted(by_category.items(), key=lambda kv: -sum(kv[1])):
        print(f"  {name:20s} {len(sizes):6d} file  {human(sum(sizes)):>10s}")
    print("\nMesi più pesanti:")
    for month, size in sorted(by_month.items(), key=lambda kv: -kv[1])[:6]:
        print(f"  {month}  {human(size):>10s}")
    print("\nFile più grandi:")
    for f in sorted(files, key=lambda f: -f["size"])[:10]:
        print(f"  {human(f['size']):>10s}  {f['date']:%d/%m/%Y}  {f['path']}")
    same = sum(n for n in by_size.values() if n > 1)
    print(f"\nFile con dimensione identica a un altro (possibili duplicati, da verificare): {same}")

    csv_path.parent.mkdir(parents=True, exist_ok=True)
    with open(csv_path, "w", newline="", encoding="utf-8-sig") as out:
        writer = csv.DictWriter(out, fieldnames=["path", "size", "date", "category"])
        writer.writeheader()
        writer.writerows(files)
    print(f"Elenco completo: {csv_path}")


async def connect():
    from pymobiledevice3 import usbmux
    from pymobiledevice3.lockdown import create_using_usbmux

    try:
        devices = await usbmux.list_devices()
    except Exception as e:
        raise ProtoError(
            "Il servizio Apple per l'USB non risponde. Installa 'Dispositivi Apple' dal "
            f"Microsoft Store (o iTunes), poi ricollega il telefono. ({type(e).__name__})"
        ) from e
    if not devices:
        raise ProtoError("Nessun iPhone trovato. Controlla il cavo e sblocca il telefono.")
    print("Sblocca l'iPhone e, se richiesto, tocca 'Autorizza' e inserisci il codice.")
    return await create_using_usbmux(serial=devices[0].serial, pair_timeout=90)


async def run(args):
    from pymobiledevice3.services.afc import AfcService
    from pymobiledevice3.services.installation_proxy import InstallationProxyService

    lockdown = await connect()
    try:
        values = lockdown.all_values
        print(f"Collegato: {values.get('DeviceName')} - {values.get('ProductType')} - iOS {values.get('ProductVersion')}")

        if args.command == "apps":
            async with InstallationProxyService(lockdown) as proxy:
                apps = await proxy.get_apps(application_type="User", calculate_sizes=True)
            rows = []
            for bundle, app in apps.items():
                static, dynamic = app.get("StaticDiskUsage"), app.get("DynamicDiskUsage")
                name = app.get("CFBundleDisplayName") or app.get("CFBundleName") or bundle
                rows.append(((static or 0) + (dynamic or 0), static, dynamic, name))
            print(f"\n{len(rows)} app installate. Totale  =  app  +  dati")
            for total, static, dynamic, name in sorted(rows, key=lambda r: -r[0])[:25]:
                s = human(static) if static is not None else "?"
                d = human(dynamic) if dynamic is not None else "?"
                print(f"  {human(total):>10s} = {s:>10s} + {d:>10s}  {name}")
            return

        async with AfcService(lockdown) as afc:
            disk = await afc.get_device_info()
            total, free = int(disk["FSTotalBytes"]), int(disk["FSFreeBytes"])
            print(f"Memoria: {human(total - free)} occupati su {human(total)}, {human(free)} liberi")

            if args.command == "media":
                print("Lettura di foto e video (può richiedere qualche minuto)...")
                media_report(await scan_media(afc), BASE_DIR / "media.csv")
            elif args.command == "copy":
                remote = args.path
                if not remote:
                    files = await scan_media(afc)
                    if not files:
                        raise ProtoError("Nessun file in DCIM")
                    remote = max(files, key=lambda f: f["size"])["path"]
                print(f"File: {remote}")
                final, digest, new = await copy_verified(afc, remote, BASE_DIR / "copie")
                print(f"{'Copiato e verificato' if new else 'Già presente, identico'}: {final}")
                print(f"SHA-256: {digest}")
    finally:
        await lockdown.close()


def main():
    sys.stdout.reconfigure(errors="replace")
    parser = argparse.ArgumentParser(description="Prototipo iPhone (sola lettura)")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("info", help="modello e spazio")
    sub.add_parser("media", help="analisi di foto e video")
    sub.add_parser("apps", help="spazio occupato dalle app")
    copy = sub.add_parser("copy", help="copia e verifica un file (default: il più grande)")
    copy.add_argument("path", nargs="?", help="percorso sul telefono, es. /DCIM/100APPLE/IMG_0001.MOV")
    try:
        asyncio.run(run(parser.parse_args()))
    except ProtoError as e:
        sys.exit(f"ERRORE: {e}")
    except KeyboardInterrupt:
        sys.exit("Interrotto.")
    except Exception as e:
        sys.exit(f"ERRORE imprevisto: {type(e).__name__}: {e}")


if __name__ == "__main__":
    main()
