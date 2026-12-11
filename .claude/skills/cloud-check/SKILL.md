---
name: cloud-check
description: Check a Chat Shelf change on GitHub, never on John's Mac. Starts the cloud run for the current branch, waits for it, reads the iPhone self-test and Mac test results, and puts the screen pictures (before and after) in John's Artifacts. Use after every Chat Shelf code change, before an iPhone install, or when John asks "did it pass", "show me the screens" or "check it". Not for installing on his phone (see CLAUDE.md) or the Mac.
---

# Cloud check

All Chat Shelf building and testing happens on GitHub (B0xfan/ChatShelf, public, free machines). John's Mac does no compiling and runs no simulator.

## Steps

1. **Push the branch.** The run builds what is on GitHub: commit the change (exact paths), then `git push -u origin HEAD`. Never push to `main` without John's say-so.
2. **Start the run.** `scripts/cloud-build.sh` prints the run's link; the run id is its last part. One run at a time: check `gh run list -R B0xfan/ChatShelf --workflow build.yml --limit 3` first and don't start a second one for the same commit.
3. **Wait without polling.** Run `gh run watch <id> -R B0xfan/ChatShelf --exit-status > /dev/null` in the background; you are told when it ends (a run takes about 15 to 25 minutes). A job that never got a machine: `gh run rerun <id> --failed`, once.
4. **Read the result.**
   - Jobs: `gh run view <id> -R B0xfan/ChatShelf --json jobs -q '.jobs[] | "\(.name) \(.conclusion)"'`
   - Failures: `gh run view <id> -R B0xfan/ChatShelf --log-failed | grep -E "FAIL|failed|error:" | head -40`
   - Known noise, not a failure of the change: "missing real-page copy" (kept out of the public project) and the Mac test "remove deletes its data store" (passes on a rerun; rerun once if no Mac code changed).
   - A real failure: fix it in the same job and go back to step 1 (at most two rounds, then tell John what is left).
5. **Get the pictures.** `gh run download <id> -R B0xfan/ChatShelf -n ios-shots -D <scratchpad>/run-<id>`. For "before" pictures, download `ios-shots` from the last green run on `main` the same way (pictures are kept 3 days; if gone, say there is no before). Look at every changed screen yourself (Read the image) before showing it: a visual fix is done only when you have seen it.
6. **Show John.** Publish one Artifacts page for the job (Artifact tool; the quickstart and `artifact-design` skill come first): the changed screens before and after, light and dark, and one plain line of result ("iPhone self-test: 0 failed"). Republish the same page for later runs in the job. Point him to it by name and link.
7. **Write it down.** Add the run id and result to the job's status in `docs/IPHONE.md`, and commit it.

## Words for John

Say what passed, what he will see differently, and what has not been seen on his real WhatsApp yet. No run ids, job names or test names unless he asks.
