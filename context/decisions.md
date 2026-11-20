# Decisions

One line each, newest last. Date, what was decided, why.

- 2026-11-07: Dropped the borrowed Cramium engine. It failed chip-style synthesis unless changed, and carried four engines where we use one.
- 2026-11-15: The trial engine (TE-16, in `isa-trial-0/`) is version 0 of our instruction set, kept exactly as it is.
- 2026-11-15: Seven instructions are enough for UART, SPI and I2C. Shown by five reference programs that pass every byte value.
- 2026-11-15: Split: Rohan writes programs, Youssef writes Verilog. Each tests alone against the reference.
- 2026-11-15: The instruction set changes only from test findings. Freeze on December 13.
- 2026-11-15: Work happens on the `stage-1-revamp` branch.

## Open (for the November 20 meeting)

See `TASKS.md`, D-01 to D-08: the twist, the host link, one engine or two, memory size, JavaScript or Python tools, extra protocols, what to drop first, how to check in over the break.
