# CLAUDE.md

@AGENTS.md

<!-- german-hub:start -->
## German hub

This project is part of the German hub — read `../CLAUDE.md` first (layout, owner policy, decisions).

- **Tracker:** this project's truth is `docs/status.json` (hub schema). After any change that moves the project — a finished item, a new todo, a decision, a platform state — update it and run `node ../tools/build-tracker.mjs`, which regenerates `tobo/tracker.html` and the hub tracker. Never hand-edit `tracker.html`.
- **Bugs:** log every bug you find in `docs/status.json` → `bugs[]` as `{ "id": "BUG-n", "title", "severity": "critical|high|medium|low", "platform": "android|ios|web|all", "found": "YYYY-MM-DD", "status": "open|fixed", "fixed_in": "<commit>", "detail" }` — the moment you find it, and again when you fix it (status + commit). Tasks stay in `todo[]`; bugs never live only in review notes.
- **Shared standards:** `../docs/production-gate.md`, `../docs/better-loop.md`, `../docs/content-client.md`, `../docs/admob-ids.json`.
- **Content** (words, ElevenLabs clips, icons, stories) comes from `../content` / the CDN; never edit another project's folder.
- **Owner rules:** commit locally, never push without approval; never create accounts or spend money; no Claude colours (pinkish coral/terracotta); never copy a reference app's code, art, audio or text; posts stay drafts until approved; shut down any emulator/simulator you booted; never `adb uninstall` Lernle (or Leben) on the owner's phone. You may lock/unlock the screen of your own sandbox emulators/simulators (owner, 9 Nov). On the owner's physical phone you may lock and wake the screen for testing (owner, 17 Nov) — never type a passcode, never set or change a PIN or any system setting.
- **Tests (owner rule):** follow `../docs/e2e-standard.md` — a fast gate `tools/verify.sh` (≤ 3 min: lint, unit, headless end-to-end flows with fakes, edge/boundary cases) runs before every commit and in CI; device runs are a separate tier. A bug fix lands with a test that fails before it. Never commit with the fast gate red.
- **Heavy jobs (emulator/simulator runs, video renders, FLUX): one at a time across the hub.** Before booting a device or starting a batch render run `../tools/heavy-lock.sh try <your-session-name> "<what>"`; if it says busy, do code/unit-test work and try again later; run `../tools/heavy-lock.sh release <your-session-name>` as soon as the device is shut down or the render ends. The Mac is shared with other projects and often near load 300.
- Ask the owner before starting any nested session.
- **Owner board (owner, 18 Nov):** the exec-voice output style prints it after the boardroom block (`node ../tools/owner-board.mjs --project tobo`). Only the hub edits `../docs/owner-board.json`; when a row of yours changes status, say so in your report.
<!-- german-hub:end -->
