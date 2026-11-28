# Golf Dungeon: notes for Claude

1. Read `HANDOVER.md` at the start of every session. Before you finish, update it: what changed, decisions made, known issues.
2. Write a small automated test for each new or changed mechanic, then run the whole suite after every change. Never push with failures.
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools/run_tests.ps1
   ```
   Add `-Import` after adding `class_name` scripts outside the editor.
3. After big changes, screenshot or render the game and look at the images yourself for visual problems.
4. Other sessions may share this folder: stage only your own files, `git pull` before pushing, push to `main`.
5. Tell Casey if any of these rules start costing more than they're worth.
