"""Does a rotation change do more damage? Plays the real addon in simulated fights.

    python tests/dps.py frost
    python tests/dps.py frost --compare ../old/SuperDK
    python tests/dps.py unholy --targets 2 --compare-mode aoe
    python tests/dps.py --verify

Without --compare it plays the current rotation. With it, the current rotation
plays against the addon in that folder, both with the same luck. --compare-mode
plays the current rotation against itself in the other mode. --verify checks the
simulator itself against results of wowsims.
"""
import argparse
import concurrent.futures
import functools
import hashlib
import json
import math
import os
import pathlib
import random
import re
import sys
from typing import NamedTuple

import run
from lupa.lua51 import LuaError, LuaRuntime

SIM = run.TESTS / "sim"
REFERENCE = SIM / "reference" / "wowsims.json"
ENGINE_FILES = ["Engine.lua", "Unholy.lua", "Frost.lua"]
SIM_FILES = ["characters.lua", "fight.lua", "damage.lua", "addon.lua", "wowsims.lua"]
LENGTH_VARIES = 5  # seconds longer or shorter, as in wowsims
BATCH = 50         # fights per job


# Playing ---------------------------------------------------------------------------

class Job(NamedTuple):
    character: str
    player: str  # "single" or "aoe" for the addon, or the name of a wowsims rotation
    folder: str  # the addon to play
    length: int
    targets: int
    seed: int
    first: int  # number of the first fight
    fights: int


class AddonError(Exception):
    """The addon in a folder cannot be played."""


# A spell that no character has is never usable, so its rotation would silently
# play as if the spell were not there.
UNKNOWN_SPELL = """
local known = {}
for _, character in pairs(Sim.characters) do
    for _, key in ipairs(character.known) do known[key] = true end
end
for key in pairs(SuperDK.Engine.spells) do
    if not known[key] then return key end
end
"""

PLAY = """
return function(character, player, seed, length, targets)
    local result = Sim.Play({
        character = character, seed = seed, length = length, targets = targets,
        player = Sim.wowsims[player] and Sim.wowsims[player]() or Sim.addon({ mode = player }),
    })
    return result
end
"""


@functools.lru_cache(maxsize=None)
def simulator(folder):
    lua = LuaRuntime(unpack_returned_tuples=True)
    for name in ENGINE_FILES:
        file = pathlib.Path(folder) / name
        if not file.is_file():
            raise AddonError(f"{folder} is not the SuperDK addon folder: it has no {name}.")
        try:
            run.load(lua, file)
        except UnicodeDecodeError:
            raise AddonError(f"{file} is not saved as UTF-8.") from None
    for name in SIM_FILES:
        run.load(lua, SIM / name)
    spell = lua.execute(UNKNOWN_SPELL)
    if spell:
        raise AddonError(f"The simulator does not know the spell {spell} in {folder}, so it cannot measure it. "
                         "CLAUDE.md, \"New spell\", says where to add it.")
    return lua.execute(PLAY)


def play(job):
    """Plays the fights of one job. The same number and seed is the same luck."""
    try:
        return play_fights(job)
    except LuaError as error:
        raise AddonError(f"The addon in {job.folder} stopped with an error: {error}") from None


def play_fights(job):
    fight = simulator(job.folder)
    total = {"dps": [], "sources": {}, "diseases": 0, "idle": 0, "refused": 0}
    for number in range(job.first, job.first + job.fights):
        luck = random.Random(f"{job.seed} {number}")
        length = job.length + luck.uniform(-LENGTH_VARIES, LENGTH_VARIES)
        result = fight(job.character, job.player, luck.randrange(1, 2**31 - 1), length, job.targets)
        total["dps"].append(result.damage / length)
        total["diseases"] += result.uptime.diseases
        total["idle"] += result.idle / length
        total["refused"] += result.refused
        for name, source in result.sources.items():
            sums = total["sources"].setdefault(name, {"casts": 0, "hits": 0, "damage": 0})
            for key in sums:
                sums[key] += source[key]
    return total


def average(parts):
    """Puts the jobs of one rotation together, in fight order, as averages per fight."""
    dps = [value for part in parts for value in part["dps"]]
    result = {"dps": dps, "sources": {}}
    for key in ("diseases", "idle", "refused"):
        result[key] = sum(part[key] for part in parts) / len(dps)
    for part in parts:
        for name, source in part["sources"].items():
            sums = result["sources"].setdefault(name, {"casts": 0, "hits": 0, "damage": 0})
            for key in sums:
                sums[key] += source[key] / len(dps)
    return result


def play_all(rotations, fights):
    """rotations: list of Job without fight numbers. Returns their averages."""
    jobs = [
        job._replace(first=first, fights=min(BATCH, fights - first))
        for job in rotations for first in range(0, fights, BATCH)
    ]
    with concurrent.futures.ProcessPoolExecutor(max(1, (os.cpu_count() or 2) // 2)) as pool:
        parts = list(pool.map(play, jobs))
    size = len(parts) // len(rotations)
    return [average(parts[i:i + size]) for i in range(0, len(parts), size)]


def mean(values):
    return sum(values) / len(values)


# Comparing ---------------------------------------------------------------------------

def compare(old, new):
    """How much more the new side does, in percent of the old average, with the
    95% range. Both lists hold the DPS of the same fights in the same order."""
    differences = [b - a for a, b in zip(old, new)]
    average_difference = mean(differences)
    variance = sum((d - average_difference) ** 2 for d in differences) / max(1, len(differences) - 1)
    spread = 1.96 * math.sqrt(variance / len(differences))
    percent, low, high = [
        value / mean(old) * 100
        for value in (average_difference, average_difference - spread, average_difference + spread)
    ]
    verdict = "BETTER" if low > 0 else "WORSE" if high < 0 else "NO CLEAR DIFFERENCE"
    return percent, low, high, verdict


# The simulator itself is not more exact than this, whatever the luck. In percent.
TOO_SMALL = 0.5
BURST = ("UnbreakableArmor", "SummonGargoyle")


def notes(percent, verdict, old, new):
    """What to keep in mind about a result. old and new: casts of every spell."""
    found = []
    if verdict != "NO CLEAR DIFFERENCE" and abs(percent) < TOO_SMALL:
        found.append(f"NOTE: less than {TOO_SMALL}% is not to be relied on. The range covers luck, not the small\n"
                     "    errors of the simulator itself.")
    for key in BURST:
        if abs(old.get(key, 0) - new.get(key, 0)) >= 0.1:
            found.append(f"NOTE: {spell_name(key)} was not pressed equally often. The simulated player uses\n"
                         "    gloves, potion and racial only together with it, so part of the difference is theirs.")
    return found


NOT_SPELLS = {"White", "White off hand", "BloodFury", "Hyperspeed", "Potion"}


def spell_name(key):
    return re.sub(r"(?<=[a-z])(?=[A-Z])", " ", key).replace(" And ", " and ").replace(" Of ", " of ")


def show(title, results):
    """results: [(column name, average)], one, or old and new."""
    print(title + "\n")
    print(" " * 26 + "".join(f"{name:>10}" for name, _ in results))

    def row(name, values, form):
        return f"    {name:22}" + "".join(f"{value:>10{form}}" for value in values)

    line = row("DPS", [mean(result["dps"]) for _, result in results], ",.0f")
    verdict = None
    if len(results) == 2:
        percent, low, high, verdict = compare(*[result["dps"] for _, result in results])
        line += f"    {percent:+.1f}%  (between {low:+.1f}% and {high:+.1f}%)"
    print(line)

    casts = [{key: source["casts"] for key, source in result["sources"].items()} for _, result in results]
    spells = sorted({key for side in casts for key in side if side[key] and key not in NOT_SPELLS},
                    key=lambda key: -max(side.get(key, 0) for side in casts))
    for key in spells:
        print(row(spell_name(key), [side.get(key, 0) for side in casts], ".1f"))
    print(row("Diseases up", [result["diseases"] for _, result in results], ".1%"))
    print(row("Doing nothing", [result["idle"] for _, result in results], ".1%"))
    if any(result["refused"] >= 0.05 for _, result in results):  # 0.0 would say nothing
        print(row("Refused by the game", [result["refused"] for _, result in results], ".1f"))
    if verdict:
        print(f"\n    Result: {verdict}")
        for note in notes(percent, verdict, *casts):
            print(f"    {note}")


# Checking the simulator against wowsims ------------------------------------------------

class Check(NamedTuple):
    name: str
    ours: float
    theirs: float
    limit: float
    ok: bool


HIT_LIMIT, DPS_LIMIT = 5, 5  # percent
GAP_LIMIT = 2                # percentage points
SMALL = 0.02                 # sources below this share of the damage are not checked

ROTATIONS = {
    "frost": ("frost_bl_pesti", "frost_uh_pesti"),
    "unholy": ("uh_2h_ss_blood", "unholy_dw_ss"),
}
SCENARIOS = [(300, 1), (60, 1), (300, 2)]  # length, targets

# wowsims' name of every source: its spell id, and #1 or #2 for the hand.
PLAYER_IDS = {
    "OtherActionAttack#1": "White", "OtherActionAttack#2": "White off hand",
    "51425#1": "Obliterate", "51425#2": "Obliterate off hand",
    "55268#1": "FrostStrike", "55268#2": "FrostStrike off hand",
    "49930#1": "BloodStrike", "49930#2": "BloodStrike off hand",
    "49921#1": "PlagueStrike", "49921#2": "PlagueStrike off hand",
    "55271#1": "ScourgeStrike", "55271#2": "ScourgeStrike shadow",
    "59131": "IcyTouch", "51411": "HowlingBlast", "49895": "DeathCoil", "49941": "BloodBoil",
    "49938": "DeathAndDecay", "55095": "Frost Fever", "55078": "Blood Plague", "50526": "Wandering Plague",
    "50463#1": "Blood-Caked Blade", "51460": "Necrosis", "50401": "Razorice", "71904": "Chaos Bane",
}
PET_IDS = {
    ("Ghoul", "OtherActionAttack#1"): "Ghoul", ("Ghoul", "47468"): "Ghoul claw",
    ("Gargoyle", "51963"): "Gargoyle",
    ("Army of the Dead", "OtherActionAttack#1"): "Army", ("Army of the Dead", "47468"): "Army claw",
}


def wowsims_sources(result):
    """The sources of one wowsims result under our names, both targets together."""
    found = [(PLAYER_IDS.get(key, key), targets) for key, targets in result["player"]["actions"].items()]
    for pet, data in result["pets"].items():
        found += [(PET_IDS.get((pet, key), f"{pet} {key}"), targets) for key, targets in data["actions"].items()]
    sources = {}
    for name, targets in found:
        sources[name] = {
            "casts": sum(t.get("casts", 0) for t in targets),
            "hits": sum(t.get(kind, 0) for t in targets for kind in ("hits", "crits", "glances")),
            "damage": sum(t.get("damage", 0) for t in targets),
        }
    return sources


def within(name, ours, theirs, limit=HIT_LIMIT):
    return Check(name, ours, theirs, limit, abs(ours - theirs) <= limit / 100 * theirs)


def gap(name, ours, theirs, limit=GAP_LIMIT):
    return Check(name, ours, theirs, limit, abs(ours - theirs) <= limit)


def swap(name, one_target, two_targets):
    """The second unholy rotation is behind on one target and ahead on two."""
    return Check(name, one_target, two_targets, 0, one_target < 0 < two_targets)


def source_checks(ours, theirs):
    """Average damage per hit of every source that matters."""
    total = sum(source["damage"] for source in theirs.values())
    checks = []
    for name, source in sorted(theirs.items(), key=lambda item: -item[1]["damage"]):
        if source["damage"] < SMALL * total:
            continue
        mine = ours.get(name, {"hits": 0, "damage": 0})
        checks.append(within(name, mine["damage"] / max(mine["hits"], 1e-9), source["damage"] / source["hits"]))
    return checks


def verify(specs, fights, scenarios, seed=1):
    """Plays wowsims' rotations. Returns [(title, [Check])]."""
    reference = json.loads(REFERENCE.read_text(encoding="utf-8"))["results"]
    wanted = [(spec, name, *scenario) for spec in specs for scenario in scenarios for name in ROTATIONS[spec]]
    played = play_all([Job(spec, name, str(run.ADDON), length, targets, seed, 0, 0)
                       for spec, name, length, targets in wanted], fights)
    ours = dict(zip(wanted, played))
    report, gaps = [], {}
    for spec in specs:
        for length, targets in scenarios:
            dps = []
            for name in ROTATIONS[spec]:
                theirs = reference[f"{spec}__{name}__{targets}t{length}"]
                mine = ours[spec, name, length, targets]
                dps.append((mean(mine["dps"]), theirs["dps"]))
                report.append((f"{name}, {length} s, {targets} target(s)", [
                    within("DPS", *dps[-1], DPS_LIMIT),
                    *source_checks(mine["sources"], wowsims_sources(theirs)),
                ]))
            first, second = dps
            mine, theirs = [(second[side] / first[side] - 1) * 100 for side in (0, 1)]
            gaps[spec, length, targets] = mine
            title = f"{ROTATIONS[spec][1]} against {ROTATIONS[spec][0]}, {length} s, {targets} target(s)"
            report.append((title, [gap("gap in %", mine, theirs)]))
    one, two = gaps.get(("unholy", 300, 1)), gaps.get(("unholy", 300, 2))
    if one is not None and two is not None:
        report.append(("unholy, 1 against 2 targets", [swap("places swap", one, two)]))
    return report


def fingerprint(sim=SIM):
    """Changes with every change to the simulator or to wowsims' results."""
    digest = hashlib.sha256()
    for file in sorted(sim.glob("*.lua")) + [sim / "reference" / "wowsims.json"]:
        digest.update(file.name.encode() + b"\0" + file.read_bytes().replace(b"\r\n", b"\n") + b"\0")
    return digest.hexdigest()


def is_verified(sim=SIM):
    stamp = sim / "reference" / "verified.json"
    return stamp.is_file() and json.loads(stamp.read_text(encoding="utf-8")).get("simulator") == fingerprint(sim)


def set_verified(passed, sim=SIM):
    stamp = sim / "reference" / "verified.json"
    if passed:
        stamp.write_text(json.dumps({"simulator": fingerprint(sim)}, indent=1) + "\n", encoding="utf-8")
    else:
        stamp.unlink(missing_ok=True)


def show_checks(report):
    failed = 0
    for title, checks in report:
        print(f"\n{title}")
        for check in checks:
            failed += not check.ok
            off = f"{(check.ours / check.theirs - 1) * 100:+6.1f}%" if check.limit == HIT_LIMIT else " " * 7
            print(f"    {check.name:24}{check.ours:10,.1f}{check.theirs:10,.1f}  {off}  {'ok' if check.ok else 'FAILED'}")
    print(f"\n{'All checks passed.' if not failed else f'{failed} checks FAILED.'}")
    return failed


# Command line --------------------------------------------------------------------------

def about(seconds):
    return f"about {seconds // 60} min" if seconds % 60 == 0 else f"about {seconds} s"


def run_verify(options):
    specs = [options.spec] if options.spec else list(ROTATIONS)
    scenarios = [(length, targets) for length, targets in SCENARIOS
                 if options.length in (None, length) and options.targets in (None, targets)]
    if not scenarios:
        print("There are wowsims results for 300 s with 1 or 2 targets and for 60 s with 1 target.", file=sys.stderr)
        return 2
    failed = show_checks(verify(specs, options.fights or 1000, scenarios, options.seed))
    if failed:
        set_verified(False)
    elif len(specs) == len(ROTATIONS) and scenarios == SCENARIOS:
        set_verified(True)
    return 1 if failed else 0


def run_addon(options):
    current = str(run.ADDON)
    mode = options.mode or "single"
    if options.compare:
        sides = [("old", options.compare, mode), ("new", current, mode)]
    elif options.compare_mode:
        sides = [(mode, current, mode), (options.compare_mode, current, options.compare_mode)]
    else:
        sides = [("now", current, mode)]
    length, targets, fights = options.length or 300, options.targets or 1, options.fights or 500
    results = play_all([Job(options.spec, side_mode, folder, length, targets, options.seed, 0, 0)
                        for _, folder, side_mode in sides], fights)
    if not is_verified():
        print("WARNING: do not trust these numbers yet. The simulator was changed after it was last\n"
              "checked against wowsims, or it failed. Run: python tests/dps.py --verify\n")
    name = {"frost": "Frost dual wield", "unholy": "Unholy two-hander"}[options.spec]
    show(f"{name}, {targets} target{'s' if targets > 1 else ''}, {about(length)}, {fights} fights",
         [(label, result) for (label, _, _), result in zip(sides, results)])
    return 0


def at_least(lowest):
    def number(text):
        value = int(text)
        if value < lowest:
            raise argparse.ArgumentTypeError(f"must be {lowest} or more")
        return value
    return number


def main(arguments=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("spec", nargs="?", choices=["frost", "unholy"])
    against = parser.add_mutually_exclusive_group()
    against.add_argument("--compare", metavar="FOLDER", help="another version of the SuperDK folder")
    against.add_argument("--compare-mode", choices=["single", "aoe"], help="the same addon in this mode")
    against.add_argument("--verify", action="store_true", help="check the simulator against wowsims")
    parser.add_argument("--mode", choices=["single", "aoe"], help="as /sdk mode in the game (default single)")
    parser.add_argument("--length", type=at_least(10), help="seconds, about (default 300)")
    parser.add_argument("--targets", type=int, choices=[1, 2], help="default 1")
    parser.add_argument("--fights", type=at_least(2), help="default 500")
    parser.add_argument("--seed", type=int, default=1, help="another number is other luck")
    options = parser.parse_args(arguments)
    if options.verify:
        return run_verify(options)
    if not options.spec:
        parser.error("say frost or unholy")
    try:
        return run_addon(options)
    except AddonError as error:
        print(error, file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())
