# Area and timing, weekly

One row per hardening run. Source: the `gds` job summary (or local harden, INF-10).

| Date | Design state | Cells | Utilisation | Worst setup slack | Notes |
| --- | --- | --- | --- | --- | --- |

No completed custom GDS run is recorded yet. Synthesis estimates below do not
complete INF-08 or REF-04's setup/hold measurement requirement.

## UART synthesis comparison, 2026-11-05

Two generic-byte, divisor-434 cores, with the same handshake/reset behavior,
were measured using [measure_uart.py](../tools/measure_uart.py). Both pass the
same exhaustive divisor-434 test. The selected core additionally passes at
divisors 1, 2, 3 and 16.

| Core | Generic FFs | Generic combinational cells | IHP mapped cells | IHP cell area (um^2) | Schematic MOS instances |
| --- | --- | --- | --- | --- | --- |
| Explicit frame counter baseline | 22 | 50 | 114 | 1901.3778 | 1230 |
| Selected marker + simplified timer | 20 | 45 | 89 | 1749.0816 | 1140 |

Reduction versus this baseline: 8.01% cell area and 7.32% schematic MOS
instances. This is not proof of a global minimum. Generic cells have unequal
physical costs, and transistor count does not account for transistor width.

[Archived machine-readable results](measurements/uart-tx-2026-11-05.json)
include per-cell counts, source SHA-256 values, tool version and library hashes.
The library is [IHP SG13CMOS5L revision
597570eec556a473d1eedb22c055545d4522f442](https://github.com/IHP-GmbH/ihp-sg13cmos5l/tree/597570eec556a473d1eedb22c055545d4522f442),
typical corner at 1.20 V, 25 C. Flow: Yosys synth without ABC, DFF library
mapping, default ABC library mapping, cleanup. No delay target is supplied for
this comparison. This standalone measurement is not asserted to use the exact
PDK revision selected by the separate Tiny Tapeout CI workflow.

The transistor count sums MOS instances (including `m` multiplicity) from each
mapped cell's IHP CDL. Fingers are not counted separately. It excludes IO pads,
tie cells, clock tree, fillers, routing and physical/timing repairs. Neither
setup nor hold timing has been signed off by this experiment.

The chip wrapper mapped to 1665.6192 um^2 / 1082 schematic MOS instances. Do not
subtract this from the standalone-core number to infer a negative wrapper cost:
flattening changes the Boolean network and ABC mapping. The FPGA demo supplies
a constant byte and request, so it is also not an apples-to-apples reusable-core
benchmark.

Reproduce from the repository root in WSL/Linux:

```sh
source ~/oss-cad-suite/environment
python3 tools/measure_uart.py
python3 tools/measure_uart.py --ihp
```

The second command downloads two files from the pinned official PDK revision.
Detailed logs, netlists and generated scripts are under
[test/output/uart_area](../test/output/uart_area/), which is git-ignored.

## FPGA measurements

2026-11-05, revision C, PG484A, nextpnr seed 1, `-nowidelut`:
30 LUT4s, 22 DFFs, 10 ALU/carry cells, 3 IOs; no block RAM or DSP usage.
The 22 DFFs include the board's two reset-synchronizer stages. Routing passed
the 50 MHz clock target, and functional simulation of the synthesized FPGA
netlist passed startup, eight `U` bytes, and asynchronous reset/restart.
This does not constitute a hardware test or an ASIC hold-time result.

Built C-only bitstream SHA-256:
`3063cdc1b985d8b693118dbdd9e71be812713d3de8dff4475fb567fb61012c27`.
Tools: Yosys 0.69+136 (`0fa1478ce`), nextpnr 0.11.1-31 (`3edea68e`),
and the Apicula installation bundled with the local OSS CAD Suite. Full build
output is in [uart-fpga-build.log](../test/output/uart-fpga-build.log).

The revision C build is generated with
[build_oss.sh](../fpga/tang_mega_138k/build_oss.sh), with logs and timing under
[build/oss-c](../fpga/tang_mega_138k/build/oss-c/). Its 50 MHz timing target is
separate from the ASIC's 20 ns constraint. FPGA LUTs, carry logic and flip-flops
must not be converted into an ASIC transistor count. Physical UART reception
remains pending until the board smoke test is run.
