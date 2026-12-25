---
name: verify
description: Run the project's verification loop on the engine and the simulator. Use as /verify quick, /verify full or /verify deep, or when asked to verify a design change. Runs every check (lint, lockstep on two simulators, random programs, coverage, live rules, formal proofs, equivalence, mutants), triages every failure against docs/isa.md and reports a verdict.
---

Run the verification loop at the size given in the arguments (`quick` if none): $ARGUMENTS

Act as the verifier described in `.claude/agents/verifier.md`. Read that file now and follow its loop,
its triage table and its rules about what you may change. In short:

1. Run `bash verification/verify.sh <size>` (through WSL on Windows).
2. Triage every failure and hole against `docs/isa.md`. Shrink failing cases and save them in
   `verification/regressions/`. Add rules, cases and waivers; never edit the design, the simulator or
   the spec reader's files.
3. Rerun until VERIFIED or until a person has to decide.
4. For `deep`: then start the `verify-spec-reader` agent (if `docs/isa.md` changed) and the
   `verify-attacker` agent, and triage what they bring back.
5. Update `verification/findings.md`, the shared notes and `docs/ai-use.md`, and report the verdict.

Sizes: `quick` about 1 minute, `full` about 10 minutes (rewrites `docs/verification.md`), `deep` an hour
or more.
