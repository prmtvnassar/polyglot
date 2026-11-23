# Results

Every measured number: what was tested, how, the number, pass or fail. Newest last. A finding goes here before the instruction set changes.

## Measurements

| Date | What | How | Number | Pass |
| --- | --- | --- | --- | --- |
| 2026-11-22 | Whole chip top, generic gates | yosys `synth -flatten` | 2,960 cells: memory 2,186, engine 592, loader 165. Memory kept whole (1,024 flip-flops) | - |
| 2026-11-22 | CI on `youssef/y-04-chip-pins` | GitHub: lint, chip test, engine tests (`src/` and reference), datasheet | All green | Pass |
| 2026-11-22 | Timing on a GW5AST-138 FPGA at 50 MHz (wrong board assumed; kept for comparison) | Gowin 1.9.12.04, GW5AST-LV138PG484AC1/I0 | Fastest clock 83.7 MHz; 8.0 ns to spare out of 20 | Pass |
| 2026-11-22 | Slowest path on the FPGA | Same build | Memory output to `pc` and `osr`: 11.6 ns, 7 logic levels | - |
| 2026-11-22 | Size on the FPGA | Same build | 250 logic cells (245 LUT, 5 ALU), 189 flip-flops, 1 block RAM, 43 pins. Under 1% of the FPGA | - |
| 2026-11-22 | Timing on the Tang Mega NEO FPGA at 50 MHz | `fpga/tang_mega_neo/build.tcl`, GW5AT-LV60PG484AC1/I0 | Fastest clock 111.5 MHz, 6 logic levels; 250 logic cells, 189 flip-flops, 1 block RAM (under 1%) | Pass |

Notes:

- The FPGA put program memory in a block RAM, giving the RAM its own copy of the next `pc` as its address. So the FPGA size says nothing about the chip, where memory is 1,024 flip-flops. Use the chip build for size.
- The same trick shows a memory with a clocked read (latches, SRAM) can work without an extra fetch stage, if it is addressed with the next `pc`. Relevant to D-04.
- FPGA timing is a rough check only. The chip build (`gds` job) gives the real number.

## FPGA board tasks (Tang Mega NEO)

Board, USB cable and laptop only. Parts that unlock more: jumper wires, 4.7 kΩ resistors, a USB logic analyzer, an I2C memory chip, an SPI device.

| ID | Task | Needs | Status | Result |
| --- | --- | --- | --- | --- |
| F-1 | Build the chip design for the FPGA: size and timing | Nothing | Done | Meets 50 MHz (above) |
| F-2 | Which board? | Photo | Done | Tang Mega NEO, GW5AT-60 (confirm with the chip ID) |
| F-3 | Board top and pin file: clock (check it is 50 MHz), reset button, LEDs, USB serial pins, from Sipeed's pin list | F-2 | To do | |
| F-4 | Board detected on USB by the Gowin programmer | Data cable in the top-left USB-C, USB-Switch on DBG | To do | Not on USB on 2026-11-22: board powered, no data connection |
| F-5 | First light: board top writes UART send into memory at start; bytes appear in a laptop terminal at 115200 | F-3, F-4 | To do | |
| F-6 | UART receive: type on the laptop, the byte shows on the LEDs | F-5 | To do | |
| F-7 | Fastest UART the laptop still receives cleanly: 115200 to 921600 (data for R-06) | F-5 | To do | |
| F-8 | Loops inside the FPGA: SPI output to input; I2C with the FPGA's own pull-ups, expect the "no acknowledge" path | F-3 | To do | |
| F-9 | Watch `pc`, `dly` and the pins with Gowin's built-in logic analyzer | F-5 | To do | |
| F-10 | Laptop loads programs over USB serial, through the loader | F-5 | To do | Leads to B-04 |
| F-11 | Real SPI and I2C devices | Parts | To do | B-04 |
