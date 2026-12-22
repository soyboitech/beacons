#!/usr/bin/env python3
"""check-signature-drift.py refuses a full address or drone serial in the files it scans, and never prints it."""

from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock
import importlib.util
import io
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "check_signature_drift", Path(__file__).resolve().parents[1] / "check-signature-drift.py")
drift = importlib.util.module_from_spec(spec)
spec.loader.exec_module(drift)


class FieldIdTest(unittest.TestCase):
    def test_a_full_serial_fails_and_a_masked_one_passes(self):
        with tempfile.TemporaryDirectory() as raw:
            note = Path(raw) / "docs/captures/note.txt"
            note.parent.mkdir(parents=True)
            for serial, hits in (("RID-1581TESTSERIAL000001", 1), ("UAS ID 1581FTEST00000000001", 1),
                                 ("RID-1581xxxxxxxxxxxxxxxx", 0)):
                with self.subTest(serial=serial), mock.patch.object(drift, "repo_root", lambda: raw), \
                        redirect_stdout(io.StringIO()) as out:
                    note.write_text(f'ssid="{serial}"\nan SSID beginning RID- by itself\n')
                    self.assertEqual(drift.check_no_field_macs(), hits)
                    self.assertNotIn(serial[-16:], out.getvalue())

    def test_a_full_address_fails_and_a_masked_one_or_a_registry_block_passes(self):
        for name in ("docs/signatures.md", "firmware/BENCH-BOARDS.md"):
            with tempfile.TemporaryDirectory() as raw:
                doc = Path(raw) / name
                doc.parent.mkdir()
                for text, hits in (("D8:1F:65:11:22:33", 1), ("d8-1f-65-11-22-33", 1),
                                   ("D8:1F:65:xx:xx:xx", 0), ("A4:DA:22:20:00:00/28", 0),
                                   ("D8:1F:65:11:22:33: two frames", 1), ("A4:DA:22:21:22:33/28", 1),
                                   ("D8:1F:65:11:22:33/24", 1), ("70:B3:D5:11:22:33/36", 1),
                                   ("A4:DA:22:21:22:33 / FF:FF:FF:F0:00:00", 2), ("A4:DA:22:00:00:00", 1),
                                   ("00:50:C2:BE:70:00 / FF:FF:FF:FF:F0:00", 0)):
                    with self.subTest(name=name, text=text), redirect_stdout(io.StringIO()) as out, \
                            mock.patch.object(drift, "repo_root", lambda: raw):
                        doc.write_text(f"| `{text}` |\n")
                        self.assertEqual(drift.check_no_field_macs(), hits)
                        self.assertNotIn("22:33", out.getvalue().replace("-", ":"))


if __name__ == "__main__":
    unittest.main()
