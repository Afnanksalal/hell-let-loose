# Tech

- Engine: Godot 4.7.2, Compatibility renderer, typed GDScript.
- Godot binary on this machine: `D:\Development Tools\Godot\4.7.2\Godot_v4.7.2-stable_win64_console.exe` (`godot` is on PATH via `godot.cmd`).
- Network: Godot high-level multiplayer over ENet. The host owns campaign state, combat results and event selection. Clients send actions and show state (D015).
- Rhythm timing: each client judges its own input against a host-synced clock and sends the score. The host validates it.
- Tests: GdUnit4 in `addons/gdUnit4`. Run `$env:GODOT_BIN="<console exe>"; .\addons\gdUnit4\runtest.cmd -a tests -c`.
- Lint and format: `python -m gdtoolkit.linter <file>` and `python -m gdtoolkit.formatter <file>` (gdtoolkit 4.5.0).
- CI import and startup: `godot --headless --path . --editor --import` then `godot --headless --path . --quit-after 120 -- --smoke-test`.
- Do not add a scripts directory or placeholder checkers. Add a tool only with the first feature that needs it, and record it in `THIRD_PARTY.md`.
- Use issue-linked branches and pull requests. Main needs passing checks.
