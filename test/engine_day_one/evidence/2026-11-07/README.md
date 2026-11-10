# Day-one evidence snapshot

This is a compact copy of the actual 2026-11-07 run. Its
[manifest](manifest.json) records a SHA-256 for every copied file; the hashes
for compressed logs are of their uncompressed contents. The snapshot is
separate from the regenerated, Git-ignored `test/output/pio_day_one/` folder.
The `PASS` in the functional summary applies to the checks it lists; it is not
an adoption-gate verdict. The original gate failed because successful mapping
required an internal startup change beyond the interface-only allowance.

- [Functional summary and limitations](verifier/summary.json) and
  [independent synthesis review](verifier/synthesis_crossreview.json).
- [Expected and observed test events](verifier/positive/events.log) and the
  [cycle-by-cycle trace](verifier/positive/cycles.csv), including program
  loading, repeated toggle, reload, WAIT, reset and restart.
- [Final synthesis log](builder/synthesis.log.gz),
  [initial synthesis failure](builder/synthesis.unmodified.failed.log.gz),
  [exit code](builder/synthesis.exit_code),
  [commands](builder/synthesis.ys), and
  [tool and target identity](builder/environment.txt).
- A [fresh unmodified synthesis attempt](builder/synthesis_unmodified.log.gz),
  its [commands](builder/synthesis_unmodified.ys) and its nonzero
  [exit code](builder/synthesis_unmodified.exit_code).
- [Mapped-netlist test](verifier/gowin_mapped_four_state/run.log) and its
  [comparison with the RTL trace](verifier/gowin_mapped_four_state/trace_comparison.json).

The recorded synthesis command file contains paths from the original machine;
use the checked-in reproduction scripts for a new run. The initial failed log
is retained to show the FPGA startup-value conflict that the documented
adaptation addressed. Since this run, the synthesis script was changed to make
the unmodified gate the default and require an explicit option for the startup
experiment; the historical review records the earlier script hash. The logs do
not establish physical-board operation, routed timing, full protocol
correctness, or ASIC area.
