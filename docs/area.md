# Area and timing, weekly

One row per hardening run. Source: the `gds` job summary (or local harden, INF-10).

| Date | Design state | Cells | Utilisation | Worst setup slack | Notes |
| --- | --- | --- | --- | --- | --- |
| 2026-11-22 | `1a1d4be` (`youssef/tt-8x4`): engine before the optimizer, 8x4 tiles | 7,102 standard cells, 140,425 µm²: 1,213 flip-flops, 3,527 logic gates, 1,617 timing-repair buffers | 11.6% of 1.225 mm² | +8.47 ns of 20 ns, slow corner (about 87 MHz). Hold +0.11 ns | 0 layout-rule, LVS and antenna errors; gate-level test passes; 4.4 mW |
| 2026-11-22 | `694a7fd` (`youssef/y-09-fpga`): engine after the optimizer, 6x4 tiles | 7,263 standard cells, 135,472 µm²: 1,194 flip-flops, 3,936 logic gates, 1,905 timing-repair buffers | 15.0% of 0.916 mm² (11.2% of 8x4) | +7.39 ns of 20 ns, slow corner (about 79 MHz). Hold +0.11 ns | Same checks pass; 4.5 mW |
| 2026-11-26 | `3529de4` (`youssef/y-09-fpga`): optimized engine, **8x4 tiles, 60 MHz** | 7,024 standard cells, 140,741 µm²: 1,194 flip-flops, 1,622 timing-repair buffers | 11.6% of 1.225 mm² | +5.27 ns of 16.666 ns, worst corner (about 88 MHz). Hold +0.10 ns | Local build (`~/harden/ci.sh`: LibreLane 3.1.0.dev4, PDK `89d42ee6`). Precheck passes; 0 layout-rule, LVS and antenna errors; gate-level test 2 of 2; 5.4 mW |
| 2026-11-26 | `youssef/isa-v1-usb-ethernet`, not committed yet (on `4db7dd2`): **instruction set v1** (CRC unit, line coder, bit clock, side-set), 8x4, 60 MHz | 9,462 standard cells, 165,938 µm²: 1,288 flip-flops, 1,881 timing-repair buffers | 13.7% of 1.225 mm² | +1.74 ns of 16.666 ns, worst corner (about 67 MHz). Hold +0.10 ns. Slowest path ends in `y` | Local build, same tools. Precheck passes; 0 layout-rule, LVS and antenna errors; gate-level test 4 of 4 (adds Ethernet send and SPI at 15 MHz); 5.9 mW |
| 2026-11-29 | `13ff581` (`youssef/isa-v1-usb-ethernet`): v1 with the CRC step and the `out` pin pair each written once (same behaviour, proved by yosys) | 9,009 standard cells, 163,463 µm²: 1,288 flip-flops, 1,849 timing-repair buffers | 13.5% of 1.225 mm² | +3.38 ns of 16.666 ns, worst corner (about 75 MHz). Hold +0.10 ns | Local build, same tools. Harden only: 0 layout-rule, LVS and antenna errors; 5.9 mW. Precheck, gate-level test, docs and FPGA did not run (the build was stopped for low memory) |
| 2026-11-28 | `rtl-redone`, not committed yet: v1 engine rewritten to the minimum (memory inside `polyglot_core.v`, 3,621 generic cells, was 4,870), same behaviour on every defined encoding | 8,406 standard cells, 156,706 µm²: 1,276 flip-flops, 1,746 timing-repair buffers | 12.97% of 1.225 mm² | +2.00 ns of 16.666 ns, worst corner (about 68 MHz). Hold +0.10 ns. Slowest path: memory read address (yosys's `pc` copy) to `crc[1]` | Local build, same tools. Precheck passes; 0 layout-rule, LVS and antenna errors; gate-level test 4 of 4, run again with the trimmed `firmware/v1` words (4 of 4); docs and FPGA (iCE40) pass; 5.8 mW |

Pictures of the layout: `docs/images/chip-v1-13ff581.png` (the whole 8x4 area; the logic fills the top-left corner) and `chip-v1-13ff581-logic.png` (that corner, 640 x 511 µm). Made with `tools/render_gds.py` from the build's GDS.

The two 2026-11-22 builds: GitHub `gds` job, LibreLane 3.1.0.dev4, IHP sg13cmos5l PDK `89d42ee6`, clock period 20 ns (`src/config.json`), placement density 60%. Corners: slow 1.08 V 125 °C, typical 1.20 V 25 °C, fast 1.32 V −40 °C. Setup slack at the typical corner was +12.6 / +12.1 ns.

What the numbers say:

- 60 MHz is met: the 8x4 build at 16.666 ns has 5.27 ns to spare in the worst corner (about 88 MHz).
- The optimizer's speed loss (87 to 79 MHz) came from the 6x4 layout, not the logic: at 8x4 the optimized core reaches about 88 MHz. Its area saving did not carry over either (140,425 to 140,741 µm²), probably because the tighter 60 MHz target makes the tool use larger cells.
- Yosys cell counts predicted none of this: they showed a 3% saving. Judge changes by the chip build, at the real size and clock.
- One engine with its flip-flop memory is about 120,000 µm². At 60% placement density, 8x4 fits about 5 engines. More needs latch or SRAM memory.
- Instruction set v1 costs 18% more area (+25,200 µm², +94 flip-flops) and most of the timing margin: 60 MHz is still met, with 1.74 ns to spare instead of 5.27. A v1 engine is about 145,000 µm², so 8x4 fits about 4, not 5. Before adding logic to the v1 engine's one big next-state block, check this margin first.
- Writing the CRC step and the pin pair once each (2026-11-29) won back almost half of that margin: +3.38 ns (about 75 MHz), 453 fewer cells, 2,475 µm² less. Shared logic shortened the slowest paths, which a yosys count (−215 generic cells) could not have shown.
- The rewrite on `rtl-redone` (2026-11-28): 4.1% less area (163,463 to 156,706 µm²), 603 fewer cells, 12 fewer flip-flops, but 1.38 ns less margin (+3.38 to +2.00 ns). About 6 ns of the slowest path are weak buffers spreading the memory read address; two hold-fix delay cells add 1.3 ns. The engine logic got smaller, the read path did not, and placement decides the rest.
