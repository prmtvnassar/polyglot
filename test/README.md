# Tests

## Engine tests

Programs, the engine Verilog and the software copy of the engine. Needs `node` and `iverilog`.

```sh
bash test/engine/run.sh
```

See `docs/isa.md` section 8 for what it checks and section 9 for testing your own files.

## Chip top test

cocotb test of `src/project.v`, the one CI runs.

```sh
cd test && make -B                 # RTL
make -B GATES=yes                  # gate level, after a chip build
gtkwave tb.fst tb.gtkw             # view the waveform
```
