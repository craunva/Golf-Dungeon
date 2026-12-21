# Golf Dungeon: notes for Claude

1. Read `HANDOVER.md` at the start of every session. Before you finish, update it: what changed, decisions made, known issues. Keep it a short current guide; detail and history are in `HANDOVER_HISTORY.md` (Grep it, don't read it whole).
2. Write a small automated test for each new or changed mechanic. After every change run the quick suite (about 90 s); run the full suite (about 100 s, adds the generator and bot runs; suites run 6 side by side) before each push. Never push with failures.
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1 -Quick
   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
   ```
   Add `-Import` after adding `class_name` scripts outside the editor. Tile and set piece suites are left out by default (Casey, 2026-12-03); add `-Content` when you change tile or set piece code. Don't add a test per new tile, only per new kind of mechanic.
3. After big changes, screenshot or render the game and look at the images yourself for visual problems.
4. Other sessions may share this folder: stage only your own files, `git pull` before pushing, push to `main`.
5. Tell Casey if any of these rules start costing more than they're worth.
