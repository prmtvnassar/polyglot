# Competition rules and limits

[Jane Street protocol emulator ASIC competition](https://blog.janestreet.com/protocol-emulator-asic-competition/). **Hard deadline: January 18, 2027. Team target: January 11.**

Source: the organisers' email of October 9, 2026 and the Tiny Tapeout docs. Questions: asic-competition@janestreet.com.

## Rules and judging

- **Teams:** solo or team, any size, one entry per team. Students and professionals welcome. The sign-up form is only for updates; no confirmation email is normal.
- **No design review** before the deadline; specific questions by email are fine.
- **Pins:** 24 digital (8 in, 8 out, 8 bidir) plus clock and reset. No analog pads, but internal analog/mixed-signal (e.g. PLL) is allowed if it passes precheck. Demo board I/O is **3.3 V**; pull-ups, transceivers and level shifters go on a [Pmod](https://tinytapeout.com/specs/pinouts/). Document any external parts.
- **Clock:** no target. Pick one that closes timing after P&R and meets your protocols.
- **Architecture:** a CPU is not required (eFPGA, multi-engine pipeline, etc. all fine), but the chip must be **reprogrammable after fabrication**, and you must ship the software side: assembler/toolchain (or bitstream flow) plus example programs.
- **Protocols:** UART, SPI, I2C first. Stretch: low-speed USB, 10 Mbit Ethernet (more line coding / CRC / clock recovery in hardware scores better). (Built in v1 and cut on 2026-11-28 in favour of a protocol compiler: `docs/results.md`.) Targets: common baud rates, SPI modes 0–3, I2C 100 and 400 kHz. Concurrency and controller+target roles are a plus.
- **Program loading** is your design. The demo-board microcontroller is the natural host.
- **Reset and power:** flops start random, so use `rst_n`. A deselected design is powered down and **loses state, so the program must be reloaded after reselect**. See [FPGA vs ASIC](https://tinytapeout.com/hdl/fpga_vs_asic/).
- **Judging:** no fixed weighting. Flexibility first (can it run protocols it was not designed for?), then protocols demonstrated, unique architecture, design and verification. Fewer protocols with strong architecture and verification can win.
- **AI tools allowed:** describe how you used them in the write-up.
- **Other shuttles:** allowed, provided the entry is its own open-source CMOS5L submission by Jan 18.
- **Flow:** use the Tiny Tapeout flow. GitHub Actions has a 6-hour limit that a nearly full design can hit; then run the [local hardening flow](https://tinytapeout.com/guides/local-hardening/).
- **Repo** can stay private until submission.

## Submission

Checked Oct 28, 2026 against the competition page; tile size rechecked Nov 22, 2026 (the page's "Update November 9th").

- **What we hand in:** public repo link with RTL, tests, and a **passing GDS/precheck**; architecture + ISA docs; assembler/toolchain with example programs; verification write-up; AI-use description (`docs/ai-use.md`). Video optional.
- **Rules stated on the page:** open source, start from the Tiny Tapeout IHP Verilog template (its main branch targets CMOS5L), `tiles: "8x4"` in `info.yaml`. 8x4 is confirmed for the March 2027 shuttle and Tiny Tapeout says tile sizes are final.
- **Form:** not published yet; it will be added closer to the deadline. The page's sign-up form emails the link.
- **To do:** make the repo public before submitting, and re-check the page for the form around mid-December.

## Timeline

Submissions close **Jan 18, 2027**. Selection announced early Feb, ahead of the **March 2027** CMOS5L shuttle. About 4 designs taped out (may change). After the deadline only small non-functional fixes (e.g. re-hardening on a newer flow) are allowed. Teammates: Tiny Tapeout Discord, competitions channel.

## Hard constraints

Every number comes from the Tiny Tapeout docs.

| Constraint | Value | Why it matters |
| --- | --- | --- |
| Max clock | \~66 MHz ([clock spec](https://tinytapeout.com/specs/clock/)) | Set by the IO pad's 66 MHz input limit. The RP2040 on the demo board generates it, 1 Hz–66.5 MHz. One cycle = 15 ns, so a 115200-baud bit is \~1000 cycles. |
| Clock insertion delay | up to 10 ns | Arrives via `mprj_io[6]`. Budget for it in timing. |
| Area | 8×4 = 32 tiles, \~202×155 µm each, about 1.0 mm² | Jane Street's own guidance: budget \~1K logic cells per tile, so \~32K cells total. |
| Flip-flops | \~320 DFFs per tile at the old \~160×100 µm tile ([memory spec](https://tinytapeout.com/specs/memory/)); tiles are now about twice that area | State is the area killer. Measure the real number with the chip build (`docs/area.md`). |
| Latch memory | \~512 bits per tile | Denser than DFFs if you can live with latches. |
| IHP SRAM macro | \~5,390 bits/tile at best (1024×8) | Allowed; more than one macro is OK if it passes precheck (see [Ken Pettit's walkthrough](https://kdp1965.github.io/ihp-um-janestreet-prism/ihp_sram_macro.html)). A 256-instruction × 16-bit ROM is 4,096 bits — about one tile. |
| IO | 8 in, 8 out, 8 bidirectional | Fixed, plus clock and reset. 3.3 V on the demo board; CMOS5L pad numbers uncharacterised. `ui_in`, `uo_out`, `uio_in`/`uio_out`/`uio_oe`. The 8 bidirectional pins with per-pin output-enable are what make open-drain protocols possible. |
| Module name | `tt_um_<github-user>_<project>` | Deviating from the exact port signature fails the build. |

## Things that go wrong

- **Flip-flops run you out of room, not gates.** About 320 per tile. Keep stored state small.
- **Routing fails before cell count does.** Build the chip layout every week so you find out early.
- **Synthesis deletes logic that never reaches an output pin.** A design that collapses to a few cells means unconnected pins, not a small design.
- **Program memory is the biggest block.** Think 32 to 256 instructions.
- **I2C clock stretching is where entries are incomplete.** Do not skip it.
