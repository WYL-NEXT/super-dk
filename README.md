# Super DK

A WoW 3.3.5a addon that shows an Unholy or Frost Death Knight which spell to press next in PvE.
It detects your spec and switches by itself when you change dual spec.
The big icon is the spell to press now, with its keybind; the small icon is the one after.
It only shows suggestions. It never casts anything.

## Install

1. Copy the `SuperDK` folder into `World of Warcraft\Interface\AddOns\`.
   The result must be `Interface\AddOns\SuperDK\SuperDK.toc`.
2. Restart the game. On the character screen, open **AddOns** and make sure Super DK is ticked.
3. Target an enemy. The icons appear below the middle of the screen, with your spec under them.

**Updating:** replace the whole folder and restart the game. `/reload` is not enough when an
update adds files. Your settings are kept.

**Coming from Unholy Helper (the old name):** delete `Interface\AddOns\UnholyHelper` first, or both
addons will run. Position and options start from the defaults again. `/udk` still works.

## Reading the icons

| You see | Meaning |
|---|---|
| Normal icon | Press it now |
| Grey icon with a number | Wait that many seconds for runes |
| Red icon | You are out of range: move closer |

## Commands

| Command | What it does |
|---|---|
| `/sdk pull 10` | Counts down to the pull and shows what to press before it. `/sdk pull stop` ends it |
| `/sdk army` | Army of the Dead, in that countdown and in the fight, on by default |
| `/sdk unlock`, `/sdk lock` | Move the icons by dragging |
| `/sdk scale 1.2` | Size, from 0.5 to 3 |
| `/sdk reset` | Default position and size |
| `/sdk auto`, `single`, `aoe` | Target mode. Auto switches to AoE at 2 enemies |
| `/sdk cds boss`, `always`, `off` | When to suggest long cooldowns: Summon Gargoyle, Empower Rune Weapon, Army of the Dead in the fight, and Raise Dead for frost. `boss` means raid bosses and the bosses of the level 80 dungeons. `off` also stops Unbreakable Armor |
| `/sdk frenzy` | Unholy: Ghoul Frenzy suggestions on or off. When off, Blood Tap is used as an extra rune |
| `/sdk dnd` | Unholy: Death and Decay on a single target, off by default |

A key to switch the target mode can be set under Esc > Key Bindings > Super DK.

## Before the pull

Type `/sdk pull 10` when your raid leader starts a 10 second countdown (any number from 3 to 60
works, and you can put it in a macro). You need no target. The icons show, each at its time:

1. Raise Dead and Bone Shield, if unholy misses them
2. Army of the Dead, 8 seconds before the pull
3. Horn of Winter, 2.5 seconds before
4. Potion of Speed, 1 second before, if you have one
5. Icy Touch at the pull

Do not move or press anything for 4 seconds while Army is channelled. It is left out when there is no
time to finish it. Its ghouls can taunt, so ask your raid first; `/sdk army` turns it off. The
countdown is only on your screen, and it stops by itself when the fight begins.

## Army of the Dead in the fight

If you did not use Army before the pull, or it is ready again, the addon suggests it once it is
clear that the target will live at least 40 more seconds. That takes 3 seconds or more. In shorter
fights Army costs more damage than it gives. Stand still for the 4 seconds: the next spell shows how long to wait.
Its ghouls can taunt here too, so turn it off with `/sdk army` if your tank does not want them.

## When the target is about to die

On one target, diseases are not refreshed any more when it has less than about 6 seconds to live.
The addon estimates that from how fast its health drops.

## Unholy rotation

Made for Glyph of Dark Death without Glyph of Disease, so diseases are refreshed with
Icy Touch and Plague Strike.

**Before the pull:** Raise Dead, Bone Shield, Horn of Winter

**One target**
1. Summon Gargoyle (runic power is saved for it during the last 10 seconds of its cooldown)
2. Icy Touch and Plague Strike when a disease is missing or about to drop
3. Blood Strike to keep Desolation up
4. Ghoul Frenzy when it is missing on the ghoul, paid with a death rune from the first blood slot.
   Blood Tap is saved to bring that rune back
5. Death Coil if runic power is about to overflow
6. Scourge Strike
7. Blood Strike with leftover blood runes (death runes only when no Scourge Strike needs them)
8. Empower Rune Weapon, Death Coil, Horn of Winter

**While Gargoyle is out:** Empower Rune Weapon as soon as the next Scourge Strike has to wait.

**Two or more:** Pestilence after both diseases are on the target, then Death and Decay,
and Blood Boil instead of the extra Blood Strikes. Blood Boil also uses death runes,
except those that Death and Decay needs in the next seconds.

## Frost rotation

Your glyphs are detected. With Glyph of Disease, Pestilence refreshes the diseases and one rune
is always kept for it. Without it, Icy Touch and Plague Strike refresh them.

**Before the pull:** Horn of Winter

**One target**
1. Icy Touch and Plague Strike when a disease is missing, Pestilence before they drop
2. Unbreakable Armor, with Blood Tap to pay for it
3. Howling Blast when Rime makes it free
4. Frost Strike when Killing Machine is up
5. Obliterate
6. Frost Strike if runic power is about to overflow
7. Blood Strike with leftover blood runes
8. Empower Rune Weapon, Raise Dead, Frost Strike, Horn of Winter

**Burst:** when Unbreakable Armor is up and Empower Rune Weapon is ready, usually in the opener,
Obliterate goes before everything but the diseases, Unbreakable Armor and a free Howling Blast.
When the runes for it run out, the last blood rune goes to Pestilence (Blood Strike without Glyph
of Disease), and then Empower Rune Weapon brings them all back. Only on one target.

**Two:** Pestilence to spread and Death and Decay, then as on one target. Killing Machine goes into
Howling Blast instead of Frost Strike.

**Three or more:** Pestilence to spread, then Death and Decay, Howling Blast, Obliterate, Blood Boil.

## Limits

- The 3.3.5 client cannot count nearby enemies. Auto mode counts those you damaged and those
  hitting the same tank as your target. After you change target, the old one can still count for
  up to 5 seconds. If it guesses wrong, set `/sdk single` or `/sdk aoe`.
- The time a target has left is an estimate. It is unknown for the first 3 seconds, and wrong when
  the damage of your group suddenly changes.
- Keybinds are found for the default action bars and Bartender4.
- It does not choose a presence for you, and does not suggest Deathchill.
- Raise Dead is only suggested with Corpse Dust in your bags or Glyph of Raise Dead.
- Blood is not supported: the icons stay hidden.

## Changing the rotation

The priority lists are in `SuperDK/Unholy.lua` and `SuperDK/Frost.lua`. After a change, run the tests:

    pip install lupa
    python tests/run.py

### Is a change better?

The tests only check that the addon follows its rules. To find out whether a change does more damage, copy the `SuperDK` folder before you change it, and let both versions play 500 simulated boss fights with the same luck:

    python tests/dps.py frost --compare ../old/SuperDK

The `Result` line is the answer: `BETTER`, `WORSE` or `NO CLEAR DIFFERENCE`. It takes a few seconds.
The range behind the percentage covers luck only. Do not rely on differences below 0.5%, because the simulated fights are not that exact.

| Option | What it does |
|---|---|
| `frost` or `unholy` | Frost dual wield (tier 9 gear) or Unholy two-hander (Icecrown gear), both in Blood Presence |
| `--length 60` | Fights of about a minute instead of five |
| `--targets 2` | Two enemies next to each other |
| `--mode aoe` | Plays in AoE mode |
| `--compare-mode aoe` | Compares the addon with itself in AoE mode |

Use the numbers to compare, not to predict your own DPS: they assume full raid buffs and a player who never moves. If you see a warning about `--verify`, run `python tests/dps.py --verify` first. It takes about a minute and checks the simulated fights against [wowsims](https://github.com/wowsims/wotlk).
