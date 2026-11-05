# UART on the Tang Mega 138K Dock

The demo sends `U` continuously at **115200 baud, 8 data bits, no parity, 1 stop
bit, no flow control**, through the board's USB-JTAG/UART connector. It uses the
same [chip wrapper](../../src/project.v) and [UART core](../../src/uart_tx.v) as
the ASIC reference. No Raspberry Pi, external adapter, breadboard or jumper
wires are required for this first test.

This directory targets the **standard 138K Dock with a PG484A package**. The
Pro and Console carrier boards have different constraints. The [Sipeed product
page](https://wiki.sipeed.com/hardware/en/tang/tang-mega-138k/mega-138k.html)
describes the onboard programmer/serial bridge; its overview and official
example projects identify PG484A despite a conflicting FPG676A sentence in the
precautions table.

## 1. Identify device revision before choosing a bitstream

Check the FPGA laser marking. Sipeed identifies the **fifth character of the
third line** as the device revision, B or C. The `C1/I0` speed suffix in the
part number does not identify this revision. See [Sipeed's illustrated
instructions](https://wiki.sipeed.com/hardware/en/tang/common-doc/questions#how-to-identify-device-version).

- **Revision C:** the open-source build produces
  [uart_demo_c.fs](build/oss-c/uart_demo_c.fs). A complete synthesis/place/route/
  bitstream build has been run lo cally. Hardware behavior remains to be checked.
- **Revision B:** use [uart_demo_b.gprj](uart_demo_b.gprj) in Gowin EDA to build a
  B bitstream. A B bitstream has not been built here. Do not program the C file
  into a B device or bypass a device mismatch warning.
- **Unknown revision:** identify it first; both project files are provided.

## 2. Connect and program SRAM

Connect a USB **data** cable to the connector labeled **JTAG/UART**, then power
on the board using its normal power arrangement. Use Gowin Programmer to scan
the device. Close any serial terminal before programming.

Select the matching device and **SRAM Program** operation, choose your `.fs`
file, and program. This is temporary FPGA configuration; power cycling loads
the previous flash image. Sipeed's [programmer example](https://github.com/sipeed/TangMega-138K-example/blob/main/system_report/fpga_programmer.md)
shows the SRAM operation. Use a current supported programmer; the
[board guide](https://wiki.sipeed.com/hardware/en/tang/tang-mega-138k/mega-138k.html#getting-started)
links the recommended versions and downloads.

For revision C, you can also use `openFPGALoader` if the USB debugger is already
accessible to that installation:

```sh
# From the repository root, revision C only. Default programming is SRAM.
openFPGALoader -b tangmega138k fpga/tang_mega_138k/build/oss-c/uart_demo_c.fs
```

Windows users can program the built file with Gowin Programmer even though it
was built in WSL. WSL USB access is not configured by these scripts. Do not add
`-f` for this initial test: that selects persistent flash programming.

## 3. Receive the bytes and save evidence

Open the board's serial COM port in a terminal at **115200 / 8N1 / no flow
control**. It should display `UUUUUU...`. The program starts automatically after
configuration, so you do not need to press a send button.

Close the terminal and run the provided read-only checker from **PowerShell in
the repository root**. It needs no Python packages:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/check_uart.ps1 -List
# Replace COM7 with the board's port; for a B build, use its .fs path instead.
powershell -NoProfile -ExecutionPolicy Bypass -File tools/check_uart.ps1 -Port COM7 -Count 1024 -Bitstream fpga/tang_mega_138k/build/oss-c/uart_demo_c.fs
```

Success prints `UART PASS: 1024 bytes of 0x55 at 115200 8N1` and saves
[uart-hardware.json](../../test/output/uart-hardware.json), including the
bitstream SHA-256 if supplied. The checker allows 100 ms for a receiver opened
mid-frame to settle, flushes that startup data, then verifies every collected
byte. It cannot measure the oscillator or prove ASIC setup/hold timing.

Press and hold the user key wired to **AB13**: TX should become idle high after
the reset reaches the core. Release it: `U` transmission should resume. Avoid
confusing a user key with the configuration or power button. Button bouncing
can produce several resets, which is acceptable for this reset-only function.

If you also have a logic analyzer, expect a bit period near **8.680 us**, a full
frame lasting **86.80 us**, and **86.82 us** between successive start edges.
Use the schematic for your exact Dock revision to locate an accessible TX test
point; U15 is the FPGA ball name, not a numbered header pin.

## 4. Rebuild with the installed open-source tools (C only)

In WSL Ubuntu, from the repository root:

```sh
source ~/oss-cad-suite/environment
bash fpga/tang_mega_138k/build_oss.sh
```

The script synthesizes the RTL, places/routes for
the C device, and checks the synthesized netlist with the board testbench.
The device selection is
`GW5AST-LV138PG484AC1/I0` with family `GW5AST-138C`, targets 50 MHz and seed 1,
and packs the bitstream. It stops on failure and records source/bitstream hashes
in [SHA256SUMS](build/oss-c/SHA256SUMS). The installed chip database only covers
C; use Gowin for B. The open-source backend comes from
[Project Apicula](https://github.com/YosysHQ/apicula).

The build disables wide LUT mapping: large Boolean detectors mapped as LUT8s
can consume more LUT4 hardware than several small gates. This is an FPGA mapping
choice; it does not change the ASIC RTL. Timing uses nextpnr's `--freq 50` clock
target. The Gowin SDC below is not consumed by this route. Treat nextpnr's timing
as a tool estimate, not measured operating speed or complete board/ASIC signoff.

## 5. Rebuild in Gowin EDA (B or C)

1. Install a version supporting your 138K revision, following the current
   [Sipeed instructions](https://wiki.sipeed.com/hardware/en/tang/tang-mega-138k/mega-138k.html#getting-started).
2. Open [uart_demo_b.gprj](uart_demo_b.gprj) or
   [uart_demo_c.gprj](uart_demo_c.gprj), matching the actual silicon revision.
3. Verify PG484A package, actual speed grade, and top module **uart_demo**.
4. Run synthesis, place/route, and bitstream generation. On a revision/project
   change, rebuild all stages rather than reusing a previous implementation.
5. Inspect the pin and timing reports. The input clock is 50 MHz and the three
   assigned pins must match the table below. Program the generated `.fs` using
   SRAM Program, then repeat the receiver check.

The supplied [SDC](uart_demo.sdc) constrains a 20 ns clock, excludes only the
external asynchronous reset path, and gives TX a nominal output budget. The
two-stage reset release logic is in [uart_demo.v](uart_demo.v). The B/C Gowin
project files have not been compiled with Gowin EDA in this session.

## Pin provenance

| Signal | FPGA ball | Electrical setting | Primary source |
| --- | --- | --- | --- |
| 50 MHz clock | V22 | LVCMOS33 | [Sipeed SD-card constraints](https://github.com/sipeed/TangMega-138K-example/blob/main/sd_card/eda_proj/src/pin.cst) |
| Active-low user reset | AB13 | LVCMOS33, pull-up | [Sipeed SD-card constraints](https://github.com/sipeed/TangMega-138K-example/blob/main/sd_card/eda_proj/src/pin.cst) |
| FPGA TX to USB bridge RX | U15 | LVCMOS33, pull-up, 4 mA drive | [Sipeed DDR/UART constraints](https://github.com/sipeed/TangMega-138K-example/blob/main/ddr_memory/ddr_memory_test_uart/src/ddr3_1v4_hs.cst) |

The vendor UART example uses 8 mA; this demo requests 4 mA for the short onboard
serial connection. No RX input is needed for a transmit-only test. Keep
external Dock GPIO at 3.3 V if you add devices later.

## If it does not work

| Symptom | Check first |
| --- | --- |
| No programmer or COM device | Correct JTAG/UART connector, data cable, board power, USB drivers |
| Device mismatch | Silicon B/C and PG484A package; use matching build |
| Programmer cannot claim USB | Close serial terminal; reconnect debugger if needed |
| No received bytes | Correct COM port, successful SRAM programming, reset key released |
| Garbled bytes | 115200/8N1/no flow control, clock at 50 MHz, correct board variant |
| Behavior disappears after power off | Expected for SRAM programming; reprogram SRAM |

Sipeed's [board FAQ](https://wiki.sipeed.com/hardware/en/tang/tang-mega-138k/mega-138k.html#frequently-asked-questions-faqs)
also documents debugger firmware problems that can produce a fourfold UART baud
error. Check the simpler causes above before considering a firmware update.

For the design reasoning, read the [UART walkthrough](../../docs/uart-tx-walkthrough.md).
