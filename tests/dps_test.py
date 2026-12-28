"""Tests for the arithmetic and the messages of dps.py."""
import contextlib
import io
import pathlib
import shutil
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import dps


def source(hits, damage):
    return {"casts": hits, "hits": hits, "damage": damage}


class Checks(unittest.TestCase):
    def test_damage_may_be_5_percent_off(self):
        self.assertTrue(dps.within("x", 104.9, 100).ok)
        self.assertTrue(dps.within("x", 95.1, 100).ok)
        self.assertFalse(dps.within("x", 105.1, 100).ok)
        self.assertFalse(dps.within("x", 94.9, 100).ok)

    def test_nothing_at_all_is_not_within(self):
        self.assertFalse(dps.within("x", 0, 100).ok)
        self.assertFalse(dps.within("x", float("nan"), 100).ok)

    def test_the_gap_may_be_2_points_off(self):
        self.assertTrue(dps.gap("x", -13.9, -15.7).ok)
        self.assertFalse(dps.gap("x", -13.5, -15.7).ok)
        self.assertFalse(dps.gap("x", -17.9, -15.7).ok)

    def test_only_sources_of_2_percent_or_more_are_checked(self):
        theirs = {"Obliterate": source(10, 900), "Razorice": source(10, 19), "White": source(10, 81)}
        ours = {"Obliterate": source(20, 1800), "Razorice": source(10, 500), "White": source(10, 90)}
        checks = {check.name: check.ok for check in dps.source_checks(ours, theirs)}
        self.assertEqual(checks, {"Obliterate": True, "White": False})

    def test_a_source_that_never_hit_fails(self):
        checks = dps.source_checks({}, {"Obliterate": source(10, 900)})
        self.assertEqual([check.ok for check in checks], [False])

    def test_the_unholy_rotations_must_swap_places(self):
        self.assertTrue(dps.swap("x", -2.6, 2.6).ok)
        self.assertFalse(dps.swap("x", -2.6, -0.1).ok)
        self.assertFalse(dps.swap("x", 0.1, 2.6).ok)


class Compare(unittest.TestCase):
    def test_the_same_fights_are_no_difference(self):
        self.assertEqual(dps.compare([100, 102, 98], [100, 102, 98]), (0, 0, 0, "NO CLEAR DIFFERENCE"))

    def test_a_steady_gain_is_better_and_a_steady_loss_worse(self):
        old = [100, 110, 90, 105]
        percent, low, high, verdict = dps.compare(old, [value * 1.01 for value in old])
        self.assertAlmostEqual(percent, 1)
        self.assertTrue(0 < low < 1 < high)
        self.assertEqual(verdict, "BETTER")
        self.assertEqual(dps.compare(old, [value * 0.99 for value in old])[3], "WORSE")

    def test_a_range_with_zero_in_it_is_no_difference(self):
        self.assertEqual(dps.compare([100, 100, 100, 100], [103, 98, 102, 98])[3], "NO CLEAR DIFFERENCE")

    def test_the_range_is_1_96_standard_errors(self):
        # Differences 1, 2, 3, 4: mean 2.5, standard deviation 1.291, divided by the root of 4.
        _, low, high, _ = dps.compare([100] * 4, [101, 102, 103, 104])
        self.assertAlmostEqual(low, 2.5 - 1.96 * 0.6455, 3)
        self.assertAlmostEqual(high, 2.5 + 1.96 * 0.6455, 3)


class Notes(unittest.TestCase):
    """What show() says below the numbers."""

    def show(self, *sides):
        """sides: (dps of every fight, {spell: casts}, refused)"""
        results = [(name, {"dps": values, "diseases": 1, "idle": 0, "refused": refused,
                           "sources": {key: {"casts": n, "hits": n, "damage": n} for key, n in casts.items()}})
                   for name, (values, casts, refused) in zip(("old", "new"), sides)]
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed):
            dps.show("title", results)
        return printed.getvalue()

    def test_a_clear_but_tiny_difference_is_not_to_be_relied_on(self):
        old = [1000, 1100, 900]
        for factor, verdict, warned in ((1.004, "BETTER", True), (0.996, "WORSE", True),
                                        (1.006, "BETTER", False), (0.994, "WORSE", False),
                                        (1, "NO CLEAR DIFFERENCE", False)):
            with self.subTest(factor):
                printed = self.show((old, {}, 0), ([value * factor for value in old], {}, 0))
                self.assertIn(f"Result: {verdict}", printed)
                self.assertEqual("less than 0.5%" in printed, warned)

    def test_another_number_of_burst_cooldowns_is_pointed_out(self):
        for spell, name in (("UnbreakableArmor", "Unbreakable Armor"), ("SummonGargoyle", "Summon Gargoyle")):
            for new, warned in ((5, False), (4.5, True), (0, True)):
                with self.subTest(spell, new=new):
                    printed = self.show(([1000, 1100], {spell: 5}, 0), ([1000, 1100], {spell: new}, 0))
                    self.assertEqual(f"NOTE: {name}" in printed, warned)

    def test_refused_presses_are_shown_when_there_are_any(self):
        self.assertIn("Refused by the game", self.show(([1000, 1100], {}, 0.3)))
        self.assertNotIn("Refused by the game", self.show(([1000, 1100], {}, 0.01)))


class CommandLine(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.folder = pathlib.Path(folder.name)

    def dps(self, *arguments):
        """Runs dps.py. Returns its exit code and everything it printed."""
        printed = io.StringIO()
        with contextlib.redirect_stdout(printed), contextlib.redirect_stderr(printed):
            code = dps.main([*arguments, "--fights", "2", "--length", "30"])
        return code, printed.getvalue()

    def addon(self, name, *change):
        """A copy of the addon, with one text in Frost.lua replaced."""
        copy = self.folder / name
        shutil.copytree(dps.run.ADDON, copy)
        if change:
            file = copy / "Frost.lua"
            text = file.read_text(encoding="utf-8")
            self.assertIn(change[0], text)
            file.write_text(text.replace(*change), encoding="utf-8")
        return str(copy)

    def test_a_folder_that_is_not_the_addon(self):
        for folder in (self.folder, self.folder / "missing"):
            code, printed = self.dps("frost", "--compare", str(folder))
            self.assertEqual(code, 2)
            self.assertIn(str(folder), printed)
            self.assertEqual(len(printed.strip().splitlines()), 1)

    def test_an_addon_with_an_error(self):
        broken = {
            "nofunction": ("local wanted = disease(s)", "local wanted = noSuchFunction(s)", "noSuchFunction"),
            "syntax": ("local wanted = disease(s)", "local wanted = = 1", "Frost.lua"),
            "unpayable": ("local wanted = disease(s)", 'local wanted = "Obliterate"', "Engine.lua"),
            "unknown": ("local wanted = disease(s)",
                        'E.spells.Fireball = { rp = 0 } local wanted = "Fireball"', "does not know the spell Fireball"),
        }
        for name, (old, new, reason) in broken.items():
            with self.subTest(name):
                folder = self.addon(name, old, new)
                code, printed = self.dps("frost", "--compare", folder)
                self.assertEqual(code, 2)
                self.assertIn(folder, printed)
                self.assertIn(reason, printed)
                self.assertNotIn("Traceback", printed)
                self.assertNotIn("Result", printed)

    def test_a_new_spell_that_the_simulator_does_not_know(self):
        # The normal way to add a spell: `usable` is false for it, so without a
        # check it would never be pressed and the change would look like nothing.
        folder = self.addon("guarded", "local wanted = disease(s)",
                            'E.spells.Fireball = { rp = 0 } if E.usable(s, "Fireball") then return "Fireball" end '
                            "local wanted = disease(s)")
        engine = pathlib.Path(folder) / "Engine.lua"
        text = engine.read_text(encoding="utf-8")
        self.assertIn("\tBloodBoil ", text)
        engine.write_text(text.replace("\tBloodBoil ", "\tFireball = { rp = 0 },\n\tBloodBoil ", 1), encoding="utf-8")
        code, printed = self.dps("frost", "--compare", folder)
        self.assertEqual(code, 2)
        self.assertIn(folder, printed)
        self.assertIn("does not know the spell Fireball", printed)
        self.assertNotIn("Result", printed)

    def test_a_file_that_is_not_utf_8(self):
        folder = self.addon("encoding")
        file = pathlib.Path(folder) / "Frost.lua"
        file.write_bytes(b"-- caf\xe9\n" + file.read_bytes())
        code, printed = self.dps("frost", "--compare", folder)
        self.assertEqual(code, 2)
        self.assertIn(folder, printed)
        self.assertIn("Frost.lua", printed)
        self.assertIn("UTF-8", printed)

    def test_numbers_that_make_no_sense(self):
        for option, value in (("--fights", "1"), ("--fights", "-3"), ("--fights", "0"),
                              ("--length", "9"), ("--length", "-5"), ("--length", "0")):
            with self.subTest(option, value=value):
                printed = io.StringIO()
                with self.assertRaises(SystemExit) as stopped, contextlib.redirect_stderr(printed):
                    dps.main(["frost", option, value])
                self.assertEqual(stopped.exception.code, 2)
                self.assertIn(option, printed.getvalue())

    def test_the_same_addon_on_both_sides(self):
        code, printed = self.dps("frost", "--compare", self.addon("same"))
        self.assertEqual(code, 0)
        self.assertIn("+0.0%  (between +0.0% and +0.0%)", printed)
        self.assertIn("Result: NO CLEAR DIFFERENCE", printed)

    def test_without_compare_there_is_no_result_line(self):
        code, printed = self.dps("unholy")
        self.assertEqual(code, 0)
        self.assertIn("Unholy two-hander, 1 target, about 30 s, 2 fights", printed)
        self.assertIn("Scourge Strike", printed)
        self.assertNotIn("Result", printed)

    def test_modes_against_each_other(self):
        code, printed = self.dps("unholy", "--targets", "2", "--compare-mode", "aoe")
        self.assertEqual(code, 0)
        self.assertRegex(printed, r"single +aoe")
        self.assertIn("Result: ", printed)

    def test_a_spec_is_needed(self):
        with self.assertRaises(SystemExit) as stopped, contextlib.redirect_stderr(io.StringIO()):
            dps.main([])
        self.assertEqual(stopped.exception.code, 2)


class Verified(unittest.TestCase):
    def test_a_change_to_the_simulator_needs_a_new_check(self):
        with tempfile.TemporaryDirectory() as folder:
            sim = pathlib.Path(folder) / "sim"
            shutil.copytree(dps.SIM, sim)
            dps.set_verified(True, sim)
            self.assertTrue(dps.is_verified(sim))
            fight = sim / "fight.lua"
            text = fight.read_bytes().replace(b"\r\n", b"\n")
            fight.write_bytes(text.replace(b"\n", b"\r\n"))
            self.assertTrue(dps.is_verified(sim), "line endings are not a change")
            fight.write_bytes(text + b"-- changed\n")
            self.assertFalse(dps.is_verified(sim))
            fight.write_bytes(text)
            self.assertTrue(dps.is_verified(sim))
            dps.set_verified(False, sim)
            self.assertFalse(dps.is_verified(sim))


if __name__ == "__main__":
    unittest.main()
