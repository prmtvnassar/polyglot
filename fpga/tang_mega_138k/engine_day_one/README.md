# Engine day-one synthesis boundary

Run from repository root in WSL Ubuntu:

```sh
bash tools/lint_engine_day_one.sh
bash tools/synth_engine_day_one.sh
```

The default attempts the original, unmodified synthesis gate and is expected
to report the startup/reset conflict described below. The separate experimental
mapping that changes internal startup values requires the explicit command
`bash tools/synth_engine_day_one.sh --fpga-normalized`. That experiment exceeds
the day-one interface-only adaptation limit and is not a passing gate result.

The unmodified core elaborates but Gowin mapping rejects an upstream initial
value/reset mismatch: two-state `bit sfrdatarr` implicitly starts at zero while
16 configuration registers asynchronously reset to nonzero defaults. The
FPGA-only [normalization script](../../../tools/normalize_engine_fpga_init.py)
changes exactly 40 conflicting startup bits to their specified reset values.
It fails if the instance names or counts differ; it neither drops all initial
values nor changes reset/instruction/update logic. A permanent
[adaptation receipt](../../../third_party/cramium_pio/fpga_adaptation.json)
records the original failure and exact signals/bits.

**Assert external reset before using this integration.** Original pre-reset
startup-zero behavior is deliberately not preserved. All functional guarantees
start after reset. The physical cold-boot/reset circuit must be established
when the actual board wrapper and pins are selected.

For independent four-state simulation of the translated core:

```sh
bash tools/synth_engine_day_one.sh --generic-core
bash tools/synth_engine_day_one.sh --normalized-generic-core
```

These export `generic_core.v` and `normalized_core.v`, both with the original
`pio_ahb` interface, under the builder output directory. Yosys `simlib.v` is
required to simulate its generated `$bwmux` primitives.

The synthesis script uses the installed OSS CAD Suite under
`~/oss-cad-suite` if available. It requires the Yosys `slang` plugin, which
supports the unchanged upstream SystemVerilog interfaces. The system Yosys
alone may not include that plugin. No new package installation is required in
the environment used for day one.

The top is [pio_day_one_top](../../../src/engine_day_one/pio_day_one_top.sv):
one shared clock for APB and all four PIO machines; asynchronous external reset
assertion with two-stage synchronous release; manufacturing/test inputs tied
inactive; dynamic APB, GPIO inputs, GPIO values and direction outputs retained.
Its 185 signal bits are an abstract synthesis boundary, not Dock-header pin
assignments. There is no external serial/SPI host bridge or physical pin map.

Synthesis maps to Gowin `gw5a` primitives with `-nowidelut`. The prospective
open-source routing device is `GW5AST-LV138PG484AC1/I0`, family `GW5AST-138C`.
The physical board's B/C revision remains unknown. Family-level synthesis does
not identify that revision, prove package placement, or produce a board-ready
bitstream. Do not program hardware from this gate.

The [20 ns clock constraint](engine_day_one.sdc) records the intended next
routing target. Yosys synthesis does not consume the SDC, so this gate cannot
claim 50 MHz timing closure. No ASIC area or timing is measured here.

Logs, environment/tool versions, generated Yosys commands, generic/mapped
statistics and netlists are written to `test/output/pio_day_one/builder/`.
That generated directory is intentionally ignored by Git. Reproduction checks
all imported SHA256 values before compilation. Preserve the
[upstream manifest and licenses](../../../third_party/cramium_pio/README.md).

Upstream shares preprocessor macros between source files; `read_slang
--single-unit` preserves that convention. The strict implicit-port type
diagnostic is explicitly demoted to a visible warning because upstream uses
wildcard connections from constant-zero `logic sfrlock` to `bit` inputs.
No width conversion or behavior is changed. All other frontend errors remain
fatal; the final netlist must also pass `check -assert` and `scc -expect 0`.
