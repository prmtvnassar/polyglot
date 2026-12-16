# Working as a team on GitHub

Rules for two people (and their AI assistants) sharing one repo without stepping on each other. Each rule comes with the reason, and most come from something that actually happened in this repo.

## The short version

1. **One task, one branch, one pull request.** Never work directly on a branch someone else is using.
2. **Never push to someone else's branch.** Open a pull request into it and let them merge.
3. **Run the tests before every push.** `bash test/run.sh`. Red tests never go to a shared branch.
4. **Small pull requests.** One idea each. Big ones don't get reviewed; they get skimmed.
5. **Commit only what you mean to.** Look at `git status` and `git diff --staged` before every commit.
6. **Write down decisions where the other person will see them**, not in chat.
7. **Pull before you start, and again before you open the pull request.**

---

## 1. Branches

**Name them after the task and the person:** `youssef/y-04-pin-wiring`, `rohan/r-03-uart`. Anyone reading the branch list knows who owns what and why it exists.

**Branch from the shared branch, freshly pulled:**

```bash
git switch youssef/y-09-fpga
git pull
git switch -c youssef/y-04-pin-wiring
```

**Keep branches short-lived.** A branch that lives a week drifts. On 2026-11-20 Rohan moved `test/engine/lockstep.js` to `tools/soft_sim/` while a change to that same file was in flight on another branch. The change had to be ported by hand. The fix is not "never move files"; it is to merge often, and to say so before a big move (see section 6).

**Delete a branch after it is merged.** Old branches confuse everyone about what is current. Here `master`, `REF-01-uart-tx`, `stage-1-revamp` and `week1_tasks_rohan` piled up until 2026-11-27, when they were deleted; their commits were checked first, and the few found on no other branch were saved in a backup file (a git bundle) on Youssef's laptop.

## 2. Commits

**One logical change per commit.** "Add pin cleaning and its test" is one commit. "Add pin cleaning, fix a typo in TASKS.md, update notes" is three.

**Message format:**

```
Add pin cleaning: two flip-flops on each input pin

Pins from outside can change exactly at a clock edge. Two flip-flops
give the first one a full clock to settle, so every part of the engine
sees the same value. Costs 2 clocks (40 ns) of delay.

Tested: test/testbenches/tb_pinsync.v, every pin arrives exactly 2 clocks late.
```

- First line: what it does, in the imperative ("Add", "Fix", "Remove"), under about 70 characters.
- Body: **why**, and how it was tested. The diff already says what changed; the message says why.
- Not: "production level", "awesome sauce", "cleaning nvim". Six months from now those tell nobody anything, and the judges will read this history.

**Look before you commit:**

```bash
git status              # what changed, what is new
git diff --staged       # exactly what will go in
```

On 2026-11-20 two scratch files (`src/ref.v`, empty, and `src/tb_cosim.v`) were committed by accident with a real change, and had to be deleted in a later commit. `git add -A` without looking is how that happens. Prefer `git add <file> <file>`.

**Never commit generated or personal files.** Editor settings (`.nvim/`, `.vscode/`), simulation output (`sim_build/`, `*.vcd`), and anything machine-specific go in `.gitignore`. If one slips in, untrack it without deleting it: `git rm --cached <file>`.

## 3. Pull requests

**What a pull request is for:** asking the owner of a branch to accept your change, with enough explanation that they can say yes without asking you anything.

**Every pull request description has four parts:**

```markdown
## What
One or two sentences. Which task (Y-04, R-03).

## Why
The problem it solves, or the decision it follows (link the decision).

## How it was tested
The exact command and its result. "All tests pass" is not enough;
paste the summary lines.

## Watch out for
Anything the reviewer might trip over: renamed files, a changed
interface, a known limit, something not tested.
```

**Keep it small.** Under about 300 changed lines is reviewable. If it is bigger, split it: first the module, then the wiring, then the test.

**Open a draft early** when you want feedback before it is done. GitHub has a "Draft" button; it says "look, but don't merge".

**Target the right branch.** Check the "base" before you click create. A pull request into the wrong branch is easy to merge by mistake.

## 4. Reviewing

**The reviewer's job is to answer three questions:** Does it do what the description says? Did the tests run, and do they cover it? Is there anything here I would not understand in a month?

**Comment on the code, never the person.** "This compare uses `=`, so if `div` shrinks while running it waits 65,536 clocks. Should it be `>=`?" beats "this is wrong".

**Say which comments block the merge.** Prefix optional ones with "nit:" (a small, optional point). Then the author knows what must change and what is taste.

**Approve or request changes explicitly.** Silence is not a review.

**As the author: answer every comment**, either with a fix or a reason. Don't resolve someone else's question without replying.

## 5. Merging and keeping branches in sync

**Pull often.** At least at the start of each work session:

```bash
git switch my-branch
git fetch
git merge origin/youssef/y-09-fpga      # bring the shared branch's changes into mine
```

**Merge vs rebase.** Both bring in the other side's changes. For us: **merge**. It never rewrites history, so it can't break anyone else's copy. Rebase only on a branch nobody else has pulled.

**Never force-push a shared branch.** `git push --force` replaces history on the server. Anyone who pulled the old history now has a broken copy. If you truly must on your own branch, use `git push --force-with-lease`, which refuses if someone else pushed in the meantime.

**Conflicts:** open the file, keep the right parts of both sides, delete the `<<<<<<<`, `=======`, `>>>>>>>` markers, then **run the tests** before committing the merge. A merge that compiles but was never tested is how bugs sneak in.

**The shared branch must always pass the tests.** If you break it, fixing it comes before anything else.

## 6. Communicating

**Decisions go in the repo**, not only in chat:

- `context/context.md`, under Decisions: one line, date, what, why.
- `TASKS.md`: tick a box only when its test passes.
- Your own notes file in the shared Dropbox folder: your log of what you did.

Chat disappears; these files are read by both people and both assistants at the start of every session.

**Announce big moves before you make them.** "I'm moving all the JavaScript to `tools/soft_sim/` tonight, please merge or push anything touching `test/engine/` first." One message saves an hour of porting.

**When you hand something over, say three things:** where it is (branch, files), how to check it (the command), and what is not done.

**Ask with the question in the message.** Not "hey, got a sec?", but "Should `push` stall when the host is full (no lost bytes, one more input wire), or keep dropping bytes? I lean stall. Need an answer by Friday for Y-07."

**Use GitHub issues for anything that needs a decision later.** One issue per question, with the options and a recommendation. Close it with a link to the commit or decision line that settled it.

## 7. Responsible changes

**Change the thing you were asked to change.** A fix plus three unrelated cleanups is four reviews disguised as one.

**Don't edit files the other person owns without telling them.** Here: Rohan owns `firmware/`, the assembler and simulator; Youssef owns `src/`, the chip build and the board. If you must touch the other side (a test that moved, a doc that names your file), say so in the pull request.

**Change the engine and the simulator together.** `test/verilog.test.js` compares `src/polyglot_core.v` with `tools/engine.js` on every tick. (Until 2026-11-28 a separate reference engine played this role; it is retired.)

**A finding before a change.** For the instruction set: write the test result that shows the need in `docs/results.md`, then change it.

**Make it reversible.** Small commits, clear messages, no force-pushes: then any mistake is one `git revert` away.

**Log AI help.** The competition requires `docs/ai-use.md` to list what AI tools did. Add a line whenever an assistant writes code or docs you keep.

## 8. A worked example, start to finish

Task Y-04: put the engine on the chip pins.

```bash
# 1. start fresh
git switch youssef/y-09-fpga && git pull
git switch -c youssef/y-04-pin-wiring

# 2. work, testing as you go
bash test/run.sh

# 3. commit in small steps, looking first
git status
git add src/project.v
git diff --staged
git commit -m "Wire pin cleaning and the engine to the chip pins" -m "Why... Tested..."

# 4. bring in anything that changed meanwhile, test again
git fetch && git merge origin/youssef/y-09-fpga
bash test/run.sh

# 5. push your own branch and open the pull request
git push -u origin youssef/y-04-pin-wiring
gh pr create --base youssef/y-09-fpga --title "Y-04: engine on the chip pins"
#    fill in What / Why / How it was tested / Watch out for

# 6. after review and merge
git switch youssef/y-09-fpga && git pull
git branch -d youssef/y-04-pin-wiring
```

## 9. Our repo's specifics

| Thing | Rule |
| --- | --- |
| Shared branch | None agreed since `stage-1-revamp` was deleted. Until we pick one, `youssef/y-09-fpga` is the base: it carries every choice so far (optimized core, 60 MHz, 8x4). The examples above use it |
| Instruction set v1 | On `pivoted-main`, without USB and Ethernet (cut 2026-11-28; `docs/results.md`) |
| Rohan's working branch | `thxgiving-break-rohan-01`. Don't push to it; open a pull request into it |
| Default branch | `main` (older; not where current work happens) |
| Line endings | LF everywhere (`.gitattributes`). Windows line endings break the assembler |
| Before every push | `bash test/run.sh` (needs `node`, `iverilog`; `verilator` for lint) |
| Testing another Verilog file | `ENGINE_V=path/to/engine.v bash test/run.sh` |
| Commits and pushes by an assistant | Only when asked |
| Chip checks | GitHub Actions minutes are used up, so the chip build, precheck and gate-level test run on Youssef's laptop with the same tools. Ask Youssef for a run before merging a change to `src/` |
