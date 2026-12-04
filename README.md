# Jump Coins

A World of Warcraft incremental game addon: every jump earns coins, and coins buy upgrades that make each jump worth more. See [ROADMAP.md](ROADMAP.md) for where it's headed.

## Install

Copy or symlink the `JumpCoins` folder into your WoW AddOns directory. For example:

```
/Applications/World of Warcraft/_forever_/Interface/AddOns/JumpCoins
```

Use the folder for your game flavor (`_forever_`, `_retail_`, `_classic_era_`, and so on).

## Playing

- A small draggable window shows your coins. Hover over it for your stats; click it to open the shop.
- The shop's **Reset progress** button wipes coins, upgrades and stats after a confirmation.
- Combo stacks and crits show on the window as they happen.
- Once you own Rhythm, dropping a combo of 20 or more shows a big announcement at the top of the screen: gold at 20+, purple "EPIC" at 50+, orange "LEGENDARY" at 100+.

### Upgrades

| Upgrade | Effect per level | Starting cost | Cost growth |
| --- | --- | --- | --- |
| Spring Boots | +1 coin per jump | 20 | ×1.33 |
| Rhythm | +1% per combo stack. Jumping again within 1.5s of landing builds a combo, up to 10 stacks. | 100 | ×1.45 |
| Lucky Landing | +1% chance for a jump to pay 10× (max level 20) | 300 | ×1.7 |
| Momentum | +2 max combo stacks (max level 10). Unlocks after earning 5K coins in total. | 2K | ×1.6 |
| Heavy Landing | +2× crit payout (max level 20). Unlocks after earning 10K coins in total. | 10K | ×1.8 |
| Combo Cashout | When a combo of 20+ ends, +5% of the coins it earned as a bonus (max level 20). Unlocks after earning 50K coins in total. | 40K | ×1.9 |

Locked upgrades show greyed out in the shop with their unlock goal, and a chat message announces each unlock.

### Leaderboard

Open it from the shop or with `/jc top`. It ranks players by the coins they've earned in total, so spending coins doesn't lower your rank.

The addon shares your characters' names and scores with online Battle.net friends on the same version of WoW, and with your guild. Their addons pass scores on to their own friends and guilds. Turn this off with the window's **Sharing** button or `/jc share`.

Scores are easy to fake, so treat it as a friendly comparison. `/jc debug` commands that change progress take a character off the board until you reset it.

### Commands

- `/jc` or `/jc toggle` shows or hides the window.
- `/jc show` and `/jc hide` show or hide it directly.
- `/jc shop` opens the shop.
- `/jc top` opens the leaderboard.
- `/jc share` turns score sharing on or off.
- `/jc lock` locks or unlocks dragging.
- `/jc count` prints your totals in chat.
- `/jc resetpos` moves the window back to its starting spot.
- `/jc reset confirm` wipes all coins, upgrades and stats.

## How jumps are detected

The addon hooks `JumpOrAscendStart`, which runs when you press the jump key. A press doesn't count while you're falling, swimming, flying or on a flight path. Two presses within 0.25s count as one. Holding the jump key down counts only the first hop.

The combo window starts when you land, not when you press jump, so long jumps don't eat into it. WoW has no landing event, so the addon checks `IsFalling()` each frame after a jump until you land.

## Code layout

Files in `JumpCoins/` load in the order listed in `JumpCoins.toc`:

- `Core.lua`: shared namespace, event bus (`ns.On` / `ns.Fire`), saved variables and save migrations.
- `Format.lua`: big-number and percent formatting.
- `Upgrades.lua`: upgrade definitions, costs and buying. Add new upgrades here.
- `Jump.lua`: jump detection, combos, crits and payouts.
- `Scores.lua`: leaderboard scores and sharing them with friends and guild.
- `UI.lua`: coin display, combo counter and crit popup.
- `Announce.lua`: banner when a combo of 20+ is dropped.
- `Shop.lua`: shop window.
- `Leaderboard.lua`: leaderboard window.
- `Debug.lua`: `/jc debug` commands for testing in game (see TESTING.md).
- `Slash.lua`: `/jc` commands.

`tests/run.lua` runs the addon offline with a stubbed WoW API, and `tools/sim.lua` simulates a player to check balance (see below).

Progress is saved per character in `JumpCoinsDB`. Leaderboard scores are saved account-wide in `JumpCoinsScoresDB`. When the save format changes, bump `ns.SAVE_VERSION` in `Core.lua` and add a migration.

## Tests and lint

The tests fake the WoW API and run the addon outside the game. They need LuaJIT, which uses the same Lua version as WoW. luacheck catches misspelled globals and other mistakes that would otherwise only show up in game.

```bash
brew install luajit luacheck
```

```bash
luacheck .
```

```bash
luajit tests/run.lua
```

`tools/sim.lua` simulates a player buying upgrades and checks the pacing targets in ROADMAP.md. Run it after any balance change:

```bash
luajit tools/sim.lua
```

CI runs all three on every pull request, and they must pass before merging.

## Releasing

Pushing a version tag packages the addon and uploads it to CurseForge and GitHub Releases. The version shown in game comes from the tag, so there's no number to edit. An unpackaged checkout shows `@project-version@` instead, which is harmless.

1. Merge everything you want in the release and check that `main` passes CI.
2. Tag the latest `main` and push the tag:

```bash
git fetch origin && git tag -a v0.3.0 -m "v0.3.0" origin/main && git push origin v0.3.0
```

3. Watch the **Release** workflow in the Actions tab.

Put `alpha` or `beta` in the tag (`v0.3.0-beta1`) to mark it as a test release. CurseForge's supported game versions come from `## Interface` in `JumpCoins.toc`, so list only versions someone has tested.

This needs the CurseForge project ID in `JumpCoins.toc` (`## X-Curse-Project-ID`) and a [CurseForge API token](https://authors.curseforge.com/#/settings/api-tokens) saved as the `CF_API_KEY` repository secret. `.pkgmeta` controls what goes in the zip.

## Contributing

`main` is protected: work on a branch and open a pull request. Project rules for people and Claude alike are in [CLAUDE.md](CLAUDE.md). Work is tracked in [GitHub issues](https://github.com/mattfwood/wow-jumping-addon/issues): assign yourself before you start. [TESTING.md](TESTING.md) has the in-game checklist and `/jc debug` commands for testing quickly.
