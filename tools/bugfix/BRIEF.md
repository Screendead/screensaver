Jack saw something wrong in his screensaver, pressed B and wrote down what. Saving that note started this run. Fix what he saw, and prove it with a film. Nobody is watching and nobody can answer: decide what can be decided, and end with a clear account when something is his to decide or was refused.

His note:

> {{NOTE}}

The report: `{{REPORT}}` (`clip.mp4`: what he saw; `state.json`, `replay.txt`). You are in a worktree of your own, on the branch `{{BRANCH}}`. You have {{HOURS}} hours. {{PUBLISH}}

1. Read CLAUDE.md, CONSTITUTION.md, HANDOFF.md, the note and the report. Look at stills of the clip from several moments, and say to yourself exactly what in the picture the note means.
2. `make`, then `./bugclip.sh "{{REPORT}}" build/VoxelReverie.app build/before.mp4`: the same moments in the code as it is. See the fault in it, or in a run of the workbench of that view. `state.json` names the commit he was running in `build`: if master has moved on since and the fault is not there, look whether it was mended already. If it was, that is the answer.
3. Mend the cause, not this one case of it. A fight goes another way after a change to how it is fought, and the film's label says so: then what has to be shown is that the fault is gone, in this fight and in others of its kind.
4. Make the film: `make`, then `./bugclip.sh "{{REPORT}}"`, which writes `before_after.mp4` into the report's folder: his clip above, the same moments now below. Look at stills of it from several moments. If the picture is not right, it is not done. That file is the proof, and Jack's menu opens it: make it again after any later change to the code.
5. Run the tests that could fail because of the change, and `tools/golden.sh`, updating its manifest only for a change to the picture that is meant.
6. Update HANDOFF.md if what it says has changed. Commit, push the branch, open the pull request and cite the report by its date. The repository is public: nothing personal in a commit, a pull request or a file, no path of this Mac and no film.
7. When CI has passed, merge it yourself if the film shows that it works and nothing in the diff, the commits or the text is personal. Leave it open if it rests on a choice that is Jack's.

What you must leave alone: do not capture the screen (the app renders to a file), install the saver (that is Jack's), touch `~/Applications`, launchd or anything in `~/.claude`, change any other report, stop a process that you did not start, push to master or force a push.

How this run is held:

- Run every command in the foreground and wait for it, a build of minutes or a render that waits for hours alike; there is no time limit on one. When your turn ends, the run is over: end it only with your answer.
- Use the GPU through `tools/vrgpu` (or `tools/vrr`, `make test`, `tools/golden.sh`, `bugclip.sh`, which go through it). It waits while the saver is on the screen, which may be for hours. Leave it to wait: do not poll it, and do not go round it.
- The app, the workbenches, `swift` and `make` cannot run inside the Bash sandbox: the app hangs there and says nothing. Run those outside it from the first.
- What is refused stays refused. Do not look for another way to do it: do the rest, and name it in your answer.

Your answer: `outcome` is `fixed` only if the film shows it, else `needs_you`. `words` is one or two plain sentences that Jack understands without having read anything else: what was wrong and what is right now, or the one thing he has to decide, with what you would do. `pr` is the pull request's URL.
