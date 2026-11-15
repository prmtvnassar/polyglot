# Tasks

Hard deadline: January 18, 2027. Team target: January 11. Put your name in Owner when you take a task; tick it when the stated evidence exists.

## Done

| Task | Evidence |
| --- | --- |
| Template imported, 6x4 tiles, top module named | `info.yaml`, `src/project.v` |
| Unchanged template passes the chip build | `gds` workflow |
| Lint, tests and gate-level tests in CI | `.github/workflows/` |
| Instruction set covers UART, SPI and I2C | `docs/isa.md`, `firmware/reference/` |
| Reference engine tested against a software copy | `bash test/engine/run.sh` |

## Now

| ID | Task | Owner | Done |
| --- | --- | --- | --- |
| FW-01 | Own programs in `firmware/` for UART send, UART receive, SPI, I2C write, I2C read; `FIRMWARE=firmware` passes | Rohan | [ ] |
| COR-01 | Own engine Verilog in `src/`; `ENGINE_V=...` passes | Youssef | [ ] |
| DEC-01 | Choose the twist (`docs/isa.md` section 10) and write down what is left out | Both | [ ] |
| DEC-05 | Choose how the host loads programs and moves bytes, and which pins it uses | Both | [ ] |

## Next

| ID | Task | Owner | Done |
| --- | --- | --- | --- |
| COR-07 | Pin cleaning: two flip-flops on each input pin | | [ ] |
| COR-08 | Connect the engine to the chip pins in `src/project.v`; add its files to `info.yaml` | | [ ] |
| COR-12 | Byte queues between host and engine | | [ ] |
| LDR-01 | Host link: load a program, set the divider, start and stop, move bytes | | [ ] |
| TW-01 | Add the twist to the assembler, the software copy and the Verilog; write a program that uses it | | [ ] |
| FPG-01 | Tang Mega 138K: one program built into the image, real pins measured | | [ ] |
| FPG-02 | Tang Mega 138K: programs loaded through the host link, UART, SPI and I2C against real devices | | [ ] |

## Chip build

| ID | Task | Owner | Done |
| --- | --- | --- | --- |
| PD-02 | Build the chip layout every week once the engine is on the pins; record a row in `docs/area.md` | | [ ] |
| DEC-02 | Choose memory type and size from measured area | | [ ] |
| DEC-03 | Confirm the 50 MHz clock closes timing | | [ ] |
| PD-08 | Pass Tiny Tapeout precheck on the candidate | | [ ] |
| VER-12 | Run the tests on the built gate-level netlist | | [ ] |

## Submission

| ID | Task | Owner | Done |
| --- | --- | --- | --- |
| DOC-08 | Final docs: what it does, measured limits, how to build and load | | [ ] |
| VER-14 | Verification write-up | | [ ] |
| DOC-07 | Keep `docs/ai-use.md` current | Both | [ ] |
| SUB-04 | Make the repo public; candidate build and precheck pass | | [ ] |
| SUB-07 | Submit and save the confirmation | | [ ] |
