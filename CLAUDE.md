# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Super DK is a World of Warcraft **3.3.5a** addon (Lua 5.1, interface 30300) that shows an Unholy or Frost Death Knight which spell to press next in PvE. It only suggests; it never casts.

## Commands

    pip install lupa                    # once: real Lua 5.1 for the tests
    python tests/run.py                 # all suites
    python tests/run.py frost_test.lua  # one suite
    python tests/dps.py frost --compare <old SuperDK folder>  # does a rotation change do more damage?
    python tests/dps.py --verify        # about a minute: checks the damage simulator itself

There is no build or lint step, and no filter for a single `test(...)`: run its suite. A new test file only runs once it is listed in `SUITES` in `tests/run.py`, with the addon files it needs.

## Architecture

Every 0.1 s, `Core.lua` runs one pipeline:

    State.Read()  ->  plain table `s`  ->  Engine.Queue(s, 2)  ->  Display.Show()

- `State.lua` and `Enemies.lua` turn the game into `s`. All times in `s` are **seconds from now**, never timestamps.
- `Engine.lua`, `Unholy.lua` and `Frost.lua` are **pure**: they see only `s` and make no WoW API calls. That is what lets the tests run hand-made fights without a client.
- `Enemies.lua` estimates the enemy count from the combat log, because the 3.3.5 client cannot count nearby enemies.

### How a priority list is evaluated

`Engine.priorities.<spec>(s)` returns the best spell that can be pressed **right now**, or `nil`. The engine calls it repeatedly on simulated future states: `search` steps to each moment a rune, cooldown or aura changes until it gets an answer, and `press` applies the result to predict the second icon.

- Guard every returned spell with `usable`, `free` or `filler`. Returning one that cannot be paid for crashes `press`; returning `nil` is how a list says "wait".
- Use `free` with `reserved` when a spell must not take runes that something more important needs by a deadline.
- The order of the `if` lines is the rotation.

The `/sdk pull` countdown does not use the priority lists: `Engine.Pull` returns its steps by time, and `Core.lua` shows them instead of the queue.

### Changes that span files

- **New spell:** `Engine.spells` (cost, runic power, cooldown), its effect in `press`, `SPELL_IDS` in `State.lua`, the priority list, then `KNOWN` in the spec's test file, `NAMES` in `addon_test.lua`, and the simulator: `spells` in `fight.lua`, its damage in `damage.lua` and `known` in `characters.lua`.
- **New field in `s`:** `State.Read`, `Sim.describe` in `tests/sim/addon.lua` (a test compares the two), and the `fight()` helper in both `engine_test.lua` and `frost_test.lua`. If it counts down, also add it to `TIMERS` in `Engine.lua`.
- **New option:** `DEFAULTS`, `commands` and `help` in `Core.lua`, then `State.Read`.
- **New addon file:** `SuperDK.toc`, in load order. The game must be restarted to see it; `/reload` is not enough.
- **Rotation or option change:** update `README.md`, which describes both to players.

## 3.3.5a specifics

- Check API signatures against 3.3.5, not retail or Classic. For example, the combat log arguments come through `...` without `hideCaster` or raid flags, and `UnitAura` returns the rank second.
- `addon_test.lua` imitates the client, and its `WIDGET` list holds only methods that exist in 3.3.5. An error "not in 3.3.5" means the addon called something newer: change the addon. Extend the list only for a method confirmed to exist in 3.3.5.
- Spells and auras are matched by localized name through `GetSpellInfo(id)`, so the addon works in every client language. Add IDs, not English names.
- `GetSpellCooldown` also reports the wait for runes, about 10 s, on spells that cost runes. `spellCooldown` in `State.lua` filters that out by duration, so a rune spell whose own cooldown is about 10 s (Ghoul Frenzy) reads as ready.

## What the tests prove

They prove that the engine follows the intended priorities, not that those priorities do the most damage. For that, compare the old and the new folder with `tests/dps.py`, for both `--length 300` and `--length 60`.

## Damage simulator

`tests/dps.py` plays the real `Engine.lua`, `Unholy.lua` and `Frost.lua` in the fight simulated by `tests/sim/`. `State.lua` does not run there, so AoE detection and talent or glyph reading are not part of its answer.

- `characters.lua` holds stats, talents and procs as numbers; `fight.lua` the clock, luck, runes and cooldowns; `damage.lua` everything that hits; `addon.lua` the addon as player; `wowsims.lua` the rotations used only by `--verify`.
- Every formula comes from wowsims. When `--verify` fails, find the wrong formula in wowsims' source; adjusting a number until it passes makes the tool worthless.
- After any change in `tests/sim/`, run the full `--verify`. It writes `reference/verified.json`; until it passes, every result carries a warning.
- Each kind of luck has its own `f:roll(name)` stream. Give new luck a new name, so old and new rotations keep sharing the rest.
