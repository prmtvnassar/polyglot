# Area and timing, weekly

One row per hardening run. Source: the `gds` job summary (or local harden, INF-10).

| Date | Design state | Cells | Utilisation | Worst setup slack | Notes |
| --- | --- | --- | --- | --- | --- |
| 2026-11-22 | `1a1d4be` (`youssef/tt-8x4`): engine before the optimizer, 8x4 tiles | 7,102 standard cells, 140,425 µm²: 1,213 flip-flops, 3,527 logic gates, 1,617 timing-repair buffers | 11.6% of 1.225 mm² | +8.47 ns of 20 ns, slow corner (about 87 MHz). Hold +0.11 ns | 0 layout-rule, LVS and antenna errors; gate-level test passes; 4.4 mW |
| 2026-11-22 | `694a7fd` (`youssef/y-09-fpga`): engine after the optimizer, 6x4 tiles | 7,263 standard cells, 135,472 µm²: 1,194 flip-flops, 3,936 logic gates, 1,905 timing-repair buffers | 15.0% of 0.916 mm² (11.2% of 8x4) | +7.39 ns of 20 ns, slow corner (about 79 MHz). Hold +0.11 ns | Same checks pass; 4.5 mW |

Both builds: GitHub `gds` job, LibreLane 3.1.0.dev4, IHP sg13cmos5l PDK `89d42ee6`, clock period 20 ns (`src/config.json`), placement density 60%. Corners: slow 1.08 V 125 °C, typical 1.20 V 25 °C, fast 1.32 V −40 °C. Setup slack at the typical corner was +12.6 / +12.1 ns.

What the numbers say:

- 60 MHz (16.67 ns) is met with about 4 ns to spare at the slow corner. The board's 60 MHz clock needs no design change.
- The optimizer's changes saved 3.5% of cell area but made the slowest path 1.1 ns longer and added 288 repair buffers. Yosys cell counts did not show either. Judge changes by this build, not by yosys.
- One engine with its flip-flop memory is about 120,000 µm². At 60% placement density, 8x4 fits about 5 engines. More needs latch or SRAM memory.
