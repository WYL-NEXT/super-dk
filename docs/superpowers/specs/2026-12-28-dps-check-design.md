# DPS check: design

Status: approved and built on 2026-12-28
Date: 2026-12-28

## Why

The goal is to make Super DK the best PvE Death Knight helper. Today the tests prove that the addon follows its own rules, but nothing shows whether those rules do the most damage. This tool answers one question: **does this rotation change do more damage, yes or no?**

It comes first because the next improvements all need it: target about to die, two-target fights, and lining up burst cooldowns.

## What you will see

    python tests/dps.py frost
    python tests/dps.py frost --compare ../old/SuperDK

The first command plays the current rotation. The second plays it against another copy of the addon folder. Example output, with made-up numbers:

    Frost dual wield, 1 target, about 5 min, 500 fights

                         old       new
    DPS               11,310    11,402    +0.8%  (between +0.6% and +1.0%)
    Obliterate            61        63
    Frost Strike          60        59
    Diseases up         99.4%     99.4%
    Doing nothing        2.1%      1.8%

    Result: BETTER

The result is `BETTER`, `WORSE` or `NO CLEAR DIFFERENCE`. The last one is shown whenever the range includes zero.

## Goals

- Run the real `Engine.lua`, `Unholy.lua` and `Frost.lua`, never a copy of the rotation.
- Show differences of 0.5% or more reliably.
- Finish a comparison of 500 fights in about a minute, so it gets used. (It takes about 5 seconds.)
- Prove its own numbers against wowsims before anyone relies on them.
- Cover both specs, one and two targets, long and short fights.

## Not goals

- Predicting your exact DPS in game. Only the difference between two rotations matters.
- Blood, tanking, PvP, or picking gear and talents.
- Three or more targets. It can come later.
- Any change to the addon itself. Nothing in the `SuperDK` folder is touched.

## What would make it a failure

- Numbers that look exact but are wrong. A wrong tool is worse than none, because it would push the rotation in the wrong direction.
- Adjusting formulas until the total matches. If the check against wowsims fails, find the wrong formula or stop and report it. No correction factors.

## Approaches considered

| Approach | Good | Bad |
|---|---|---|
| **A. Own simulator that runs the addon files (chosen)** | Tests exactly what players get; quick to rerun | Damage formulas must be copied correctly |
| B. Rewrite the rotation for wowsims | Formulas already tested | Tests a hand-made copy; needs Go; must be redone for every change |
| C. Read combat logs from raids | Real numbers from the server | Luck and movement hide small differences; every test needs a raid |

A was chosen on 2026-12-28. C may be used later as a final check.

## How it works

    dps.py  ->  fight simulator (Lua)  ->  Engine.Queue(s, 1)  ->  press the spell  ->  add up damage

1. The simulator holds the fight: time, runes, runic power, diseases, procs, cooldowns and pets.
2. It describes the fight as the same table `s` that `State.Read` builds in the game, and asks the engine what to press.
3. It presses that spell when it is ready, plus a reaction delay of 0.1 s, the addon's own update time. Spells off the global cooldown get the same delay.
4. It jumps from event to event instead of moving in small time steps, for speed.

**Same luck for both sides.** Old and new play each fight with the same random numbers, with a separate stream for each kind of luck (crits, misses, Killing Machine, Rime, and so on). This makes small differences visible. The range in the output is the 95% confidence interval of the per-fight differences.

**Fight length varies by up to 5 seconds,** as in wowsims, so a rotation cannot win just because a cooldown happens to fit.

### Game rules

Formulas come from wowsims (MIT licence, commit `563e4a0`), and each one names its source file in a comment. The licence text goes next to the code.

Rules the simulator must follow that the addon does not know about:

- A rune left unused in combat gets up to 2.5 s off its next cooldown. wowsims and TrinityCore do this; AzerothCore's version differs by 0.25 s, which is ignored.
- A missed, dodged or parried rune spell puts its rune on a 1.5 s cooldown. This is the server rule (TrinityCore, AzerothCore). wowsims does not spend the rune at all; the difference is small because the characters rarely miss.
- Unbreakable Armor, Blood Tap and Empower Rune Weapon do not use the global cooldown.
- Runic power depends on talents. For frost: Icy Touch 15, Plague Strike 10, Howling Blast 20, and 5 for a free Howling Blast. The Howling Blast values are for one target; it gives 5 more for each extra target hit, as in wowsims.
- Death and Decay has a 30 s cooldown, 5 s less per point in Morbidity.

The target is wowsims' standard one: level 83 boss, 10,643 armor, full raid buffs and debuffs, Bloodlust, and the last 35% of the fight counted as low health.

Everything that does damage is included: white hits, strikes, diseases, Wandering Plague, Necrosis, Blood-Caked Blade, Unholy Blight, Death and Decay, the ghoul, Gargoyle and Army of the Dead.

**On-use items, potions and racials:** the addon does not suggest these, so the simulated player uses them by one fixed rule for both sides: together with Unbreakable Armor (frost) or Gargoyle (unholy). When the two sides press that cooldown a different number of times, the tool says that part of the difference comes from these items. wowsims' own rotations keep their own rules during the check below. Army of the Dead is used only by wowsims' own rotations during the check below.

**Presence:** when the addon plays, both specs stay in Blood Presence for the whole fight, because the addon does not suggest presences. wowsims' own rotations switch presence as they are written.

### Characters

| | `frost` | `unholy` |
|---|---|---|
| Weapon | Dual wield | Two-hander |
| Gear (wowsims set) | Tier 9, `p3_frost` | Icecrown, `p4_uh_2h` |
| Talents | `23050005-32005350352203012300033101351` | `-320050500002-2302003320032052003150013133151` |
| Glyphs | Frost Strike, Obliterate, Disease | Ghoul, Icy Touch, Dark Death |
| Presence | Blood | Blood |

`unholy` is the build you play: two-hander, 3 points in Reaping, Blood Presence. wowsims has no such build, so it starts from wowsims' "Unholy 2H" and moves 3 points from Necrosis to Reaping. Of the 7 ways tried, that one did the most damage in wowsims.

The exact stats of both characters are saved in the reference file.

## Proving the numbers

wowsims was run once in Docker on 2026-12-28, 3,000 fights per result. The results are in `tests/sim/reference/wowsims.json`, so nobody needs Docker to use the tool. The setup was tested first by repeating a result wowsims publishes itself: 11,428.1 DPS against 11,428.05.

`python tests/dps.py --verify` plays the same rotations, rewritten by hand as Lua functions in the test folder, in our simulator. All three checks must pass:

**1. Each spell hits as hard as in wowsims.** The average damage per hit of every source that makes up 2% or more of the damage must be within 5%. This finds a wrong formula even when the total happens to look right.

**2. Total damage is within 5%.**

| Rotation | 1 target, 5 min | 1 target, 1 min | 2 targets, 5 min |
|---|---|---|---|
| Frost `frost_bl_pesti` | 11,428 | 14,096 | 12,679 |
| Unholy `uh_2h_ss_blood` | 14,068 | 19,213 | 14,625 |

**3. The gap between two rotations is within 2 percentage points.** This matters most, because comparing is the tool's job.

| Comparison | 1 target, 5 min | 1 target, 1 min | 2 targets, 5 min |
|---|---|---|---|
| Frost: `frost_uh_pesti` against `frost_bl_pesti` | -15.7% | -8.2% | -16.7% |
| Unholy: `unholy_dw_ss` against `uh_2h_ss_blood` | -2.6% | +1.1% | +2.6% |

The unholy rotations swap places between one and two targets, because `unholy_dw_ss` uses Death and Decay. The simulator has to show the same swap in the two 5-minute fights.

`uh_2h_ss_blood` is wowsims' `uh_2h_ss` starting in Blood Presence instead of Unholy Presence.

Measured on 2026-12-28 with 1,000 fights each: total damage between -0.9% and +0.5% in all twelve fights, gaps within 0.9 points, and no source more than 3.1% off (most within 1%). The unholy rotations swap places as they should: -2.3% on one target, +2.9% on two.

If a check fails, `dps.py` prints a warning above every result until it passes.

## Order of work

1. **Frost, one target,** with `--verify` passing for the 5-minute fight.
2. **Unholy, one target,** with `--verify` passing for the 5-minute fight.
3. **`--compare`** with the result line. From here on the tool is useful.
4. **Short fights** (`--length 60`), then **two targets** (`--targets 2`), each with `--verify` passing.

If step 1 or 2 cannot pass, stop there and decide again.

**Two targets and AoE mode:** the addon turned on AoE at 3 enemies when this was written (now at 2, because of this tool), and that rule is in `State.lua`, which the simulator does not run. So the tool has `--mode single` or `--mode aoe`, and `--compare-mode` plays both modes against each other. That directly answers whether AoE should start at 2 enemies: measured on 2026-12-28 with 1,500 fights, unholy gains 13.2% in 5 minutes and 9.9% in 1 minute, frost 0.2% and 3.2%. The frost gain in long fights is too small to rely on. Strikes hit only the first target; both take diseases and area damage.

## Where it goes

- `tests/dps.py`: the command.
- `tests/sim/`: the Lua files for the fight, damage, characters and wowsims' rotations.
- `tests/sim/reference/`: wowsims' results, its licence, and the scripts that made them. Already there.
- `tests/sim_test.lua`: tests for the game rules above, run by `tests/run.py` with the others.
- One test checks that the simulator's `s` has the same fields as `State.Read`, so the two cannot drift apart.
- `README.md` and `CLAUDE.md` get a short section each.

It needs nothing beyond `lupa`, which the tests already use.

## Left to the builder

- How the Lua files are split, and how events are scheduled.
- Whether fights run in parallel to reach the speed goal.
- Whether trinket and enchant procs are played out or averaged into the stats, as long as the check passes.
- The wording of the output, as long as the result line stays.
