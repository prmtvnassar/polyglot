# ISA trial 0: TE-16 teaching engine

TE-16 is a small teaching instruction set built on 2026-11-15 to learn how a
protocol engine works. **It is not our frozen ISA** (ISA-03 and ISA-09 are
still open). Everything here is self-contained: nothing in `src/`, `test/`,
`info.yaml` or CI refers to this folder, so deleting it removes the trial
without side effects.

## What is here

| Path | What |
| --- | --- |
| `lab/te16_core.v` | The core: 98 lines, single-cycle, 64 × 16 flip-flop program memory |
| `lab/te16_core_mutant.v` | The same core with one deliberate bug (`x != 0` → `x > 1`), used to prove the lockstep check can fail |
| `lab/engine.js` | Assembler, tick-level model and independent UART/SPI/I2C models (runs in node and in the pages) |
| `lab/test_engine.js` | Protocol tests for the model: `node test_engine.js` |
| `lab/tb_lockstep.v`, `lab/dump_case.js`, `lab/dump_cases.sh`, `lab/lockstep.sh` | RTL against the model, every register after every tick, at `div = 1` |
| `lab/page.src.html`, `lab/build.js` → `lab/lab.html` | The protocol lab page (edit and run programs) |
| `viz/tb_viz.v`, `viz/viz_dump.js`, `viz/dump_all.sh`, `viz/run_all.sh`, `viz/compare.js` | Clock-by-clock RTL traces at `div = 3`, also compared with the model |
| `viz/viz.src.html`, `viz/build_viz.js` → `viz/core.html` | The core anatomy page (datapath stepper driven by those traces) |
| `viz/synth_stat.sh` | Generic Yosys synthesis and cell counts |
| `choices/choices.html` | Every design choice and encoding bit explained, plus the 23 open decisions |

The three `.html` files are self-contained; open them in a browser.

## Rerunning the checks

Node runs on Windows (Git Bash); Icarus and Yosys run in WSL with
oss-cad-suite. Generated files go into `run/` folders, which are git-ignored.

```sh
# model tests (node)
cd isa-trial-0/lab && node test_engine.js

# lockstep at div = 1: step 1 in Git Bash, step 2 in WSL
bash isa-trial-0/lab/dump_cases.sh
bash isa-trial-0/lab/lockstep.sh                       # expect 5 × MATCH, 1,201 ticks
bash isa-trial-0/lab/lockstep.sh te16_core_mutant.v    # expect 5 × MISMATCH

# clock-by-clock traces at div = 3: step 1 in Git Bash, step 2 in WSL, step 3 in Git Bash
bash isa-trial-0/viz/dump_all.sh
cd isa-trial-0/viz && bash run_all.sh
node compare.js        # expect 0 mismatches in all four protocols (690 ticks)
node build_viz.js      # rebuilds core.html from the traces

# synthesis (WSL)
cd isa-trial-0/viz && bash synth_stat.sh   # 3,121 cells, 1,024 memory flip-flops, 842 muxes
```

## Results recorded on 2026-11-15

- All four protocol programs pass against the independent models; UART receive
  tolerates −5.75% to +5.25% clock mismatch.
- RTL matches the model on every tick: 1,201 ticks at `div = 1`, 690 ticks at
  `div = 3`. The mutant fails every case.
- Generic synthesis: 3,121 cells; 1,024 of 1,106 flip-flops are program memory.
  Not IHP cells, not placed, not timed.

What to carry forward and what still has to be decided is in
`choices/choices.html` (part 3).
