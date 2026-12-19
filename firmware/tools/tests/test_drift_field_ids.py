#!/usr/bin/env python3
"""check-signature-drift.py refuses a full drone serial in the files it scans, and never prints it."""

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


if __name__ == "__main__":
    unittest.main()
