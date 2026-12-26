"""Check profile isolation and privacy without asserting any timing thresholds."""

import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

import performance as perf


class ProfileTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.env = patch.dict(os.environ, XDG_STATE_HOME=str(self.root / "one"), DHGP2_PERF_VARIANT="")
        self.env.start()
        self.addCleanup(self.env.stop)
        history = patch.object(perf, "HISTORY", self.root / "profiles")
        history.start()
        self.addCleanup(history.stop)

    def test_installations_and_variants(self):
        first = perf.local_group()
        self.assertEqual(first, perf.local_group())
        with patch.dict(os.environ, XDG_STATE_HOME=str(self.root / "two")):
            self.assertNotEqual(first, perf.local_group())
        with patch.dict(os.environ, DHGP2_PERF_VARIANT="private label"):
            self.assertNotEqual(first, perf.local_group())
            self.assertNotIn("private label", perf.local_group())
        self.assertEqual(first, perf.local_group())

    def test_cross_machine_deltas_are_suppressed(self):
        current = dict(id="3", group="one", engine="4.8", workload="a", commit="abc",
                       dirty=True, tree="new", metrics={"arena_tick_us": perf.stats([20])})
        foreign = dict(current, id="2", group="two", metrics={"arena_tick_us": perf.stats([10])})
        local = dict(current, id="1")
        self.assertEqual(perf.baseline(current, [foreign, local]), local)
        self.assertIsNone(perf.baseline(current, [foreign]))
        legacy = local.copy()
        del legacy["group"]
        self.assertIsNone(perf.baseline(current, [legacy]))
        with contextlib.redirect_stdout(io.StringIO()) as output:
            perf.report(current, foreign)
        self.assertIn("Deltas omitted", output.getvalue())
        self.assertNotIn("%", output.getvalue())

    def test_record_and_legacy_output_exclude_device_names(self):
        revision = {"group": perf.local_group(), "commit": "abc", "dirty": False}
        (self.root / "revision.json").write_text(json.dumps(revision))
        raw = dict(engine="4.8", cpu="private CPU", hostname="private hostname",
                   samples={"arena_tick_us": [10, 20, 30]})
        (self.root / "headless.json").write_text(json.dumps(raw))
        with patch.object(perf, "revision", return_value=revision):
            run = perf.record(self.root)
        path = perf.HISTORY / (run["id"] + ".json")
        self.assertNotIn("private", path.read_text())
        del run["group"]
        run.update(cpu="private CPU", renderer=["gl", "private GPU", "1280x720"])
        path.write_text(json.dumps(run))
        with contextlib.redirect_stdout(io.StringIO()) as output:
            perf.report(perf.load_history()[0], None)
        self.assertNotIn("private", output.getvalue())


if __name__ == "__main__":
    unittest.main()
