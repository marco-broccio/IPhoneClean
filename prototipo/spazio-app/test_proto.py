"""Prove con un iPhone simulato."""

import asyncio
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

import iphone_proto as p

DATE = datetime(2026, 3, 14, 12, 0)


class FakeAfc:
    def __init__(self, files, corrupt_second_read=False):
        self.files, self.corrupt, self.opens, self.handles = files, corrupt_second_read, 0, {}

    async def listdir(self, folder):
        prefix = folder + "/"
        return sorted({f[len(prefix) :].split("/")[0] for f in self.files if f.startswith(prefix)})

    async def stat(self, path):
        if path in self.files:
            return {"st_ifmt": "S_IFREG", "st_size": len(self.files[path]), "st_mtime": DATE}
        return {"st_ifmt": "S_IFDIR", "st_size": 0, "st_mtime": DATE}

    async def fopen(self, path):
        self.opens += 1
        data = self.files[path]
        if self.corrupt and self.opens == 2:
            data = data[:-1] + b"?"
        self.handles[self.opens] = [data, 0]
        return self.opens

    async def fread(self, handle, size):
        data, pos = self.handles[handle]
        self.handles[handle][1] = pos + size
        return data[pos : pos + size]

    async def fclose(self, handle):
        del self.handles[handle]


VIDEO = "/DCIM/100APPLE/IMG_0002.MOV"
FILES = {
    "/DCIM/100APPLE/IMG_0001.HEIC": b"a" * 10,
    "/DCIM/100APPLE/IMG_0001.MOV": b"b" * 20,
    VIDEO: bytes(range(256)) * 40000,  # ~10 MB, più blocchi
    "/DCIM/101APPLE/IMG_0003.PNG": b"c" * 5,
}


class ProtoTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dest = Path(tmp.name)

    def copy(self, afc):
        return asyncio.run(p.copy_verified(afc, VIDEO, self.dest))

    def test_scan_and_categories(self):
        files = asyncio.run(p.scan_media(FakeAfc(FILES)))
        found = {f["path"].rsplit("/", 1)[1]: f["category"] for f in files}
        self.assertEqual(
            found,
            {
                "IMG_0001.HEIC": "Foto",
                "IMG_0001.MOV": "Live Photo (video)",
                "IMG_0002.MOV": "Video",
                "IMG_0003.PNG": "Screenshot/PNG",
            },
        )

    def test_copy_is_identical_dated_and_not_repeated(self):
        final, _, new = self.copy(FakeAfc(FILES))
        self.assertTrue(new)
        self.assertEqual(final, self.dest / "2026" / "03" / "IMG_0002.MOV")
        self.assertEqual(final.read_bytes(), FILES[VIDEO])
        self.assertEqual(final.stat().st_mtime, DATE.timestamp())
        self.assertFalse(self.copy(FakeAfc(FILES))[2])
        self.assertEqual(list(final.parent.iterdir()), [final])

    def test_different_file_with_same_name_is_not_overwritten(self):
        old = self.dest / "2026" / "03" / "IMG_0002.MOV"
        old.parent.mkdir(parents=True)
        old.write_bytes(b"altro")
        final = self.copy(FakeAfc(FILES))[0]
        self.assertEqual(final.name, "IMG_0002 (2).MOV")
        self.assertEqual(old.read_bytes(), b"altro")

    def test_failed_verification_keeps_only_the_part_file(self):
        with self.assertRaises(p.ProtoError):
            self.copy(FakeAfc(FILES, corrupt_second_read=True))
        self.assertEqual([f.name for f in self.dest.rglob("*") if f.is_file()], ["IMG_0002.MOV.part"])


if __name__ == "__main__":
    unittest.main()
