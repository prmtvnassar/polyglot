# Protocol tricks: bending protocols to do more with 8 pins

Research for D-06 (extra protocols) and D-01 (our twist), 2026-11-26, done by an AI research agent; every idea has its source. Score: 1-5 for "impressive and easy to show on our chip" (the agent's judgement). "Needs" is our own estimate.

## The ten to try first

| # | Idea | What it is | Needs on our engine | Source |
| --- | --- | --- | --- | --- |
| 1 | WS2812 LED strip | Each LED bit is a long or short high pulse; 3 SPI bits per LED bit at 2.4 MHz, or our own timing | Nothing: a program | [ACME](https://www.acmesystems.it/www/foxd27_ws2812b/foxd27_ws2812b.md), [ws2812.pio](https://git.soton.ac.uk/ebp1g21/using-ws2812/-/commit/8e5b34130136a766f486921b353a7b1fef902d2c) |
| 2 | SPI daisy chain | Devices pass data through each other; one select line for all. TI shows chains of 20 and 63 | Nothing: a longer transfer (`pull y` count) | [ADI](https://www.analog.com/en/resources/technical-articles/daisychaining-spi-devices.html), [TI SLVAE25](https://ti.com/lit/pdf/slvae25) |
| 3 | 1-Wire (temperature sensors) | Open-drain time slots on one wire; can be built from a UART | Open drain, which I2C already has | [Maxim tutorial 214](https://www.analog.com/en/resources/technical-articles/using-a-uart-to-implement-a-1wire-bus-master.html) |
| 4 | Per-pin invert | One XOR per pin: inverted UART (SBUS), WS2812 idling low | 8 gates | [gbraad/SBUS](https://github.com/gbraad/SBUS) |
| 5 | Wait with a time limit | SMBus resets after 35 ms of clock held low; framing by clock idle | Done in v1 (`wait ..., N`) | [TI SLAA249](https://ti.com/lit/pdf/slaa249) |
| 6 | Auto-baud | LIN: a long break, then 0x55; time the edges to set the speed | An edge-timing counter that loads the divider | [TI SDAA220](https://www.ti.com/document-viewer/lit/html/SDAA220/GUID-BEBF6F02-AE4B-49B7-BB06-2A97BAACE56F) |
| 7 | One-wire half-duplex UART | Dynamixel servos: send and receive on one wire in turn | Open drain or pin direction | [Robotis](https://emanual.robotis.com/docs/en/dxl/protocol2/) |
| 8 | 10BASE-T link pulse + Manchester send | Ethernet from pins and 3 resistors | Built in v1 (`eth_tx.asm`), cut on 2026-11-28 with USB (`docs/results.md`) | [kingyoPiyo](https://github.com/kingyoPiyo/Pico-10BASE-T) |
| 9 | Side-set | Clock and data in one instruction | Done in v1 | [Pico i2c.pio](https://rust-digger.code-maven.com/src/pio-0.2.1/tests/pico-examples/i2c.pio) |
| 10 | Wired-AND arbitration (CAN style) | On an open-drain line a 0 wins, so the lowest ID wins with no collision | Compare the bit sent with the bit read back, then branch | [Cornell lecture](https://ocw.ece.cornell.edu/files/2019/06/3140_L05.-Bus-Protocols.pdf) |

## Other ideas found

- **SPI:** 3-wire SPI (data in and out share a pin) [ADI AN-1248](https://www.analog.com/en/resources/app-notes/an-1248.html); select lines through a 74HC138 (3 pins, 8 devices); Dual and Quad SPI ("almost four times" faster, but 6 of our 8 pins) [ST AN4760](https://www.st.com/resource/en/application_note/dm00227538-quadspi-interface-quadspi-on-stm32-microcontrollers-stmicroelectronics.pdf); no select line, framing by clock idle (SSI encoders, 15-25 µs) [ADI AN-2614](https://www.analog.com/en/resources/app-notes/an-2614.html); delayed sampling for long cables (what `spi.asm` does for our pin delay).
- **I2C:** I3C keeps I2C devices working and then switches to push-pull at 12.5 MHz [NXP](https://www.nxp.com/docs/en/training-reference-material/TIP-1109-MIPI-I3C-CN-1.pdf); address translators [LTC4316](https://learn.adafruit.com/adafruit-ltc4316-i2c-address-translator); general call reset (address 0, then 0x06); SMBus CRC-8 error check.
- **UART:** 9-bit address mode for many devices on one pair [Zilog AN0146](https://www.zilog.com/docs/z8encore/appnotes/an0146.pdf); DMX break of at least 92 µs; IrDA pulses 3/16 of a bit [Microchip](https://onlinedocs.microchip.com/oxy/GUID-199548F4-607C-436B-80C7-E4F280C1CAD2-en-US-1/GUID-CDB8E5FE-D046-438F-97E3-DB3D580ECE02.html).
- **Sharing pins between protocols:** ST sensors pick SPI or I2C by their select pin; JTAG to SWD by a 16-bit pattern (0xE79E) [Microchip](https://onlinedocs.microchip.com/oxy/GUID-D66D5975-7307-4F73-B6BE-948F23183301-en-US-3/GUID-40B3DC03-98F1-46EB-8608-DB96BB775CCF.html); Microchip's single-wire interface at 230.4 kbaud [SWI](https://developerhelp.microchip.com/xwiki/bin/view/applications/swi/). On our chip, any pin pair switches protocol by loading a different program.
- **Speed tricks:** oversampling with a majority vote (3 samples, a noise flag) [STM32](https://www.manualslib.com/manual/3287447/St-Stm32f405.html?page=976); two engines started in step (one sends while one receives) [Pico SDK](https://sourcevu.sysprogs.com/rp2040/picosdk/files/src/rp2_common/hardware_pio/include/hardware/pio.h); time-sharing one engine across slow protocols (Ubicom "virtual peripherals") [AN38](https://pic.hallikainen.org/techref/scenix/lib/io/osi2/serial/an38.pdf).

Left out for now: Quad SPI (pins), I3C (few cheap devices), charlieplexing (not a protocol), two engines in step (waits on D-03).
