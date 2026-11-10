# Cramium PIO day-one extraction

Unmodified sources from [buncram/cram-soc](https://github.com/buncram/cram-soc)
commit `8a08e7e14c064331d7bffa5dfe61d1072ab606fe`.

The extraction retains the complete four-state-machine PIO, wire-facing
`pio_ahb` APB wrapper, generic register support and input/clock-domain helpers.
Only state machine 0 is enabled by the day-one tests. This is a functional
baseline, not a compact final ASIC implementation.

Reproduce from the adjacent pinned research checkout with
`python tools/import_cramium_pio.py`. [source_manifest.json](source_manifest.json)
lists every source, upstream revision and SHA256. [sources.f](sources.f) is
ordered relative to this directory. Includes require `soc_oss/rtl/common` and
`soc_oss/rtl/amba`; define `FPGA` and select top `pio_ahb`.

The checked-in extraction is enough to run the smoke tests and verify its
recorded hashes with `python tools/import_cramium_pio.py --check`. A fresh clone
may not contain the adjacent research checkout. The independent comparison
against upstream Git objects and a new import require that checkout at the
pinned revision.

All file-level notices are retained. The extraction includes BSD-2-Clause
SPDX notices, candidate files with CERN-OHL-W notices, generic support files
without individual SPDX notices, and the upstream [CERN-OHL-W license](LICENSE).
Do not label the entire extraction as BSD-only. There are no local changes to
the imported upstream files.

Gowin synthesis requires a narrow FPGA-only power-up adaptation after
elaboration; imported source files remain unchanged. This changes internal
startup values and exceeds the day-one interface-only adaptation limit. See the
[adaptation receipt](fpga_adaptation.json) and
[synthesis integration notes](../../fpga/tang_mega_138k/engine_day_one/README.md).
External reset before engine use is mandatory; original pre-reset startup-zero
behavior is not part of that FPGA integration contract.

The APB interface and PIO execution clock must share the same 50 MHz source in
the day-one integration. Physical FPGA revision B/C is not established by this
source extraction; synthesis target selection does not identify the board.
