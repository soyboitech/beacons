#!/usr/bin/env python3
"""The "What's new" scripts of the flasher pages, run in node over a stand-in page.

web/index.html carries its copy inline. The sibling site's js/whats-new.js is the same code for
flash.html and flash-revb.html, so every case runs over both when the sibling has it.
"""

import json
import shutil
import subprocess
import unittest

# First: importing test_release_tools is what puts firmware/tools on sys.path.
from test_release_tools import SIBLING_STAGER, TOOLS, release
from release_tools import load_changelog


PAGE = TOOLS.parents[1] / "web/index.html"
SITE_SCRIPT = SIBLING_STAGER.parents[1] / "js/whats-new.js"

# One card per run. The output is what the block shows: null while hidden, else [tag, text] rows.
HARNESS = r"""
const { code, label, files } = JSON.parse(require('fs').readFileSync(0, 'utf8'));
class El {
  constructor(tag) { this.tag = tag; this.kids = []; this.textContent = ''; }
  appendChild(kid) { this.kids.push(kid); return kid; }
  rows() { return [[this.tag, this.textContent], ...this.kids.flatMap(k => k.rows())]; }
  set innerHTML(_) { throw new Error('innerHTML must not be used'); }
}
const box = new El('box');
box.hidden = true;
box.getAttribute = name => ({ 'data-fw': label })[name];
box.parentNode = { querySelector: () => ({ getAttribute: () => './manifest.json' }) };
globalThis.window = globalThis;
globalThis.document = {
  createElement: tag => new El(tag), querySelector: () => box, querySelectorAll: () => [box] };
globalThis.fetch = url => url in files
  ? Promise.resolve({ json: async () => JSON.parse(files[url]) }) : Promise.reject(new Error(url));
(0, eval)(code);
setTimeout(() => console.log(JSON.stringify(box.hidden ? null : box.rows().slice(1))), 20);
"""


@unittest.skipUnless(shutil.which("node"), "node is unavailable")
class WhatsNewPageTests(unittest.TestCase):
    def scripts(self):
        yield "web/index.html", PAGE.read_text(encoding="utf-8").rpartition("<script>")[2].partition(
            "</script>")[0]
        if SITE_SCRIPT.is_file():
            yield "js/whats-new.js", SITE_SCRIPT.read_text(encoding="utf-8")

    def shown(self, label, listed, changes, body=None):
        """The texts both scripts show, which must agree apart from the headings' case and level.
        `body` replaces every response."""
        results = []
        for name, code in self.scripts():
            files = {
                "./changelog.json": json.dumps({"changes": changes}),
                "./manifest.json": json.dumps({"version": listed}),
                "./firmware/firmware-latest.json": json.dumps(
                    {"schema": 1, "changes": changes, "builds": {label: {"version": listed}}}),
            }
            if body is not None:
                files = dict.fromkeys(files, body)
            proc = subprocess.run(
                ["node", "-e", HARNESS], text=True, capture_output=True,
                input=json.dumps({"code": code, "label": label, "files": files}))
            self.assertEqual((proc.returncode, proc.stderr), (0, ""), name)
            rows = json.loads(proc.stdout)
            results.append(rows and [text if tag == "li" else text.lower()
                                     for tag, text in rows if text])
        self.assertTrue(all(result == results[0] for result in results), results)
        return results[0]

    def test_the_real_notes_per_board_and_version(self) -> None:
        changes = load_changelog(TOOLS.parent)
        for label in ("beacon board rev-B", "mesh-detect-ACAB"):
            mine = [(r["version"], [n["text"] for n in r["notes"] if label in n.get("builds", [label])])
                    for r in changes]
            for at, (listed, notes) in enumerate(mine):
                expected = [f"what's new in v{listed}", *notes] if notes else []
                older = [row for v, texts in mine[at + 1:] if texts for row in (f"v{v}", *texts)]
                if older:
                    expected += ["earlier versions", *older]
                with self.subTest(label=label, listed=listed):
                    self.assertEqual(self.shown(label, listed, changes), expected or None)

    def test_versions_compare_as_numbers_and_a_release_past_the_listing_is_left_out(self) -> None:
        changes = [release(v, {"text": v}) for v in ("2.11.0", "2.10", "2.9.9", "2.0.1024")]
        self.assertEqual(self.shown("b", "2.10.0-rc1", changes),
                         ["what's new in v2.10.0-rc1", "2.10", "earlier versions", "v2.9.9", "2.9.9"])

    def test_only_older_notes_are_not_called_new(self) -> None:
        changes = [release("2.1.0", {"text": "x", "builds": ["other"]}),
                   release("2.0.0", {"text": "old"})]
        self.assertEqual(self.shown("b", "2.1.0", changes), ["earlier versions", "v2.0.0", "old"])

    def test_bad_entries_are_skipped_and_good_ones_kept(self) -> None:
        notes = [None, 1, "x", [], {}, {"text": 5}, {"text": "  "}, {"text": "null", "builds": None},
                 {"text": "string", "builds": "b"}, {"text": "other", "builds": ["B"]},
                 {"text": "<b>kept</b>", "builds": [3, "b"]}]
        changes = [None, 7, "2.0.0", [], {}, release(2, {"text": "x"}), release("2.0.x", {"text": "x"}),
                   {"version": "2.0.1", "notes": {"text": "x"}}, release("2.0.0", *notes)]
        self.assertEqual(self.shown("b", "2.0.0", changes), ["what's new in v2.0.0", "<b>kept</b>"])

    def test_what_is_shown_is_capped(self) -> None:
        many = [release(f"2.0.{n}", *[{"text": "x" * 400}] * 20) for n in range(30, 0, -1)]
        rows = self.shown("b", "2.0.30", many)
        self.assertEqual(sum(row.startswith("v2") for row in rows), 9)   # plus the new one
        self.assertEqual([len(row) for row in rows if row.startswith("x")], [300] * 120)

    def test_a_feed_with_nothing_usable_shows_nothing(self) -> None:
        good = [release("2.0.0", {"text": "x"})]
        for changes in (None, [], {}, "x", 1, {"version": "2.0.0"}):
            with self.subTest(changes=changes):
                self.assertIsNone(self.shown("b", "2.0.0", changes))
        for listed in (None, "", "beta", 2, "0.0.0", "1.9.9"):
            with self.subTest(listed=listed):
                self.assertIsNone(self.shown("b", listed, good))
        for body in ("", "null", "[]", "{}", "<!DOCTYPE html>", '{"builds": {}}'):
            with self.subTest(body=body):
                self.assertIsNone(self.shown("b", "2.0.0", good, body=body))


if __name__ == "__main__":
    unittest.main()
