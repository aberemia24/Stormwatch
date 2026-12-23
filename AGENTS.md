<!-- bmad:context -->
<!-- Verified 2026-12-05 against 8aa6f73. Managed by bmad-project-context; edits inside this block are replaced on refresh. Keep anything you want preserved outside the markers. -->

## Stormwatch

Maelstrom Weapon addon for Enhancement Shamans on World of Warcraft: Forever (`## Interface: 16001`). Lua 5.1, no build step; the BigWigs packager builds the release zip. Forever runs the modern (Midnight-era) client API, not the old 1.x Classic API. This repo usually sits inside the private `wowaddons` workspace at `../../`, which holds the lint and format tools, the API reference and the in-game error reader.

## Policy

- Write code, comments, commit messages, CHANGELOG.md and README.md in English.
- Never add agent attribution: no agent `Co-Authored-By:` trailers and no "Generated with ..." lines in commits, PRs, issues or files.
- Write user-facing text (changelog, README, CurseForge page, commit messages) in plain, natural language: short concrete sentences about what the player sees, no hype, filler or AI-style phrasing.
- Never claim something works in game until the maintainer confirms it; agents cannot run the client.
- Don't edit CHANGELOG.md as part of a change; the maintainer writes it before a release, and the packager publishes it as the CurseForge release notes.
- Keep `## Version: @project-version@` in `Stormwatch.toc`; the packager fills it from the `v*` tag.
- Never modify `Libs/`; the libraries are copied verbatim.
- Add every new file that is not part of the addon (docs, agent files, tooling) to `ignore:` in `.pkgmeta`, otherwise it ships to players in the zip.
- Push a `v*` tag only when the maintainer asks; it publishes to GitHub and CurseForge at once.

## Where things are

- Before touching game-driven frames (aura container slots, application and duration bars, glows), read the rules at the top of `Native.lua`; they come from `Blizzard_AuraContainer` and in-game testing.
- API ground truth: `../../reference/wow-ui-source` (Forever branch), `Interface/AddOns/Blizzard_APIDocumentationGenerated`. Ketho's annotations are retail and do not prove an API exists in Forever.

## Running and verifying

- Lint from the workspace root: `scripts/check.ps1 addons/Stormwatch`. A W113 undefined-variable warning on an API name usually means it does not exist in Forever.
- CI (`.github/workflows/ci.yml`) runs the tests and luacheck on every push, and a release tag publishes only when they pass. It lints with this repo's own trimmed `.luacheckrc`: after using a new Blizzard API, regenerate it from the workspace root with `python -I scripts/gen_luacheckrc.py --addon Stormwatch`.
- Format with the workspace's StyLua: `../../tools/stylua/stylua.exe .`; its tab-indent `stylua.toml` and `.styluaignore` (keeps `Libs/` untouched) live in the workspace root.
- In-game test loop: the maintainer runs `/reload`, then `python -I scripts/bugs.py 10 Stormwatch` from the workspace root prints the latest Lua errors. SavedVariables are written only on /reload or logout.

## Conventions that differ from defaults

- Run each unit of work (build steps, refreshes, work done in event handlers) through `ns.Run(tag, fn, ...)`, so errors reach BugGrabber with their stack instead of failing silently.
- Read Blizzard APIs that can fail or return secret values through `ns.Get(fn, ...)`, and test values with `ns.Secret(v)`, not a bare `issecretvalue` (it may be nil).
- Create or rebuild frames only through `ns.Rebuild()` or `ns.AfterCombat(key, fn)`; game-driven containers and slots cannot be created in combat.
- Declare new globals and SavedVariables at the top of the file with `-- luacheck: globals ...`.

<!-- /bmad:context -->
