# How AI tools were used

Required by the organisers. Keep this current; one line per use, newest last.

| Date | Tool | Used for | Reviewed by |
| --- | --- | --- | --- |
| 2026-10-28 | Claude Code | Repo scaffolding: setup guide, CI lint workflow, PR template, task list, doc skeletons | nassar |
| 2026-11-01 | Codex | Corrected and expanded design-guide.tex: RTL semantics, CDC, timing, capture sizing, verification, physical sign-off and learning exercises; revised prose with the humanizer skill and checked the LaTeX/PDF build | Pending team review |
| 2026-11-01 | Codex | Aligned TASKS.md with guide revision 0.2, added missing host/CDC/capture/verification work, revised acceptance criteria and checked task dependencies while preserving recorded owners and completion status | Pending team review |
| 2026-11-15 | Claude Code | `docs/isa.md`; `firmware/reference/i2c_read.asm`; engine tests in `test/engine/`; fixed capital-letter names in the assembler in `isa-trial-0/`; removed empty files; trimmed `README.md`, `Roadmap.md`, `TASKS.md`, `docs/SETUP.md`, `docs/info.md`, `test/README.md` | Pending team review |
| 2026-11-20 | Claude Code | Y-01 to Y-03: engine in `src/te16_core.v` and `src/te16_imem.v`, pin cleaning in `src/pin_sync.v` with `test/engine/tb_pinsync.v`, twist shortlist; an agent checked the engine with 19 broken copies and a side-by-side run against the reference; `lockstep.js` now rebuilds random cases from their seed so 5,000 fit in memory; `.gitattributes` for LF line endings | Pending team review |
| 2026-11-20 | Claude Code | Repo cleanup: merged `docs/submission.md` into `Roadmap.md` and `context/decisions.md` + `context/notes.md` into `context/context.md`; deleted `docs/SETUP.md`; trimmed `isa-trial-0/` and moved `core.html` up a level; started `docs/rohan-updates.md`; moved `engine.js` into `tools/` as the only copy; pointed the tests and docs at `firmware/` after `firmware/reference/` was removed; moved `isa-trial-0/` into `tools/` and `tools/soft_sim/`; merged `origin/stage-1-revamp` into `week1_tasks_rohan` and resolved the conflicts | rohannella |
| 2026-11-20 | Claude Code | `docs/youssef-learning/engine-explained.md` (engine from first principles, paper method and cost sheet for designing an instruction set), `docs/youssef-learning/github-teamwork.md`, yosys synthesis pictures and reports in `docs/youssef-learning/images/`, `docs/youssef-updates.md` | Pending team review |
| 2026-11-22 | Claude Code | CI job `engine` in `.github/workflows/test.yaml`: runs `test/engine/run.sh` on `src/` and on the reference on every push | Pending team review |
| 2026-11-22 | Claude Code | Y-04: engine on the chip pins with a temporary SPI loader in `src/project.v`; `info.yaml`, `test/Makefile`, `docs/info.md`; new chip test `test/test.py` (UART send and receive through the pins), checked with planted bugs | Pending team review |
| 2026-11-22 | Claude Code | FPGA build script `fpga/tang_mega_138k/` (Gowin, size and timing); `docs/results.md` with the first measurements and the FPGA board task list | Pending team review |
