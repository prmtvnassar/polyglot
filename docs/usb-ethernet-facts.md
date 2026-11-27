# USB and Ethernet: checked facts

What the two candidate protocols need, each fact with its source. Checked 2026-11-26. "Not found" means no source was found; do not rely on it.

## USB low-speed

| Fact | Value | Source |
| --- | --- | --- |
| Speed | 1.5 Mbit/s, ±1.5%. At 60 MHz that is exactly 40 clocks per bit | [beyondlogic, USB in a nutshell ch. 2](https://www.beyondlogic.org/usbnutshell/usb2.shtml) |
| Encoding | A 0 flips the lines, a 1 leaves them. After six 1s in a row a 0 is inserted (bit stuffing) | [Wikipedia, USB communications](https://en.wikipedia.org/wiki/USB_communications) |
| End of packet | Both lines low for 2 bit times, then idle for 1 | [beyondlogic ch. 3](https://www.beyondlogic.org/usbnutshell/usb3.shtml), Wikipedia |
| Packet | 8-bit sync, 8-bit packet type, 5-bit checksum on tokens, 16-bit checksum on data, at most 8 data bytes | beyondlogic ch. 3 |
| Keep-alive | The host sends an end-of-packet every 1 ms when idle. A device suspends after 3 ms of silence | beyondlogic ch. 2 |
| Answer time | A device answers in 2 to 6.5 bit times (7.5 with a fixed cable). The host gives up after 16 to 18 | [TI USB 2.0 checklist](https://ti.com/lit/pdf/spraat5) (second-hand; the spec is section 7.1.18) |
| Pull-ups | A low-speed device pulls D- high through 1.5 kΩ. The host pulls both lines down through 15 kΩ | beyondlogic ch. 2, Wikipedia |
| Levels | Low 0 to 0.3 V, high 2.8 to 3.6 V | Wikipedia |
| Edge times, skew between D+ and D- | Not found | |

## Ethernet 10BASE-T, sending only

| Fact | Value | Source |
| --- | --- | --- |
| Encoding | Manchester. A 1 is low then high, a 0 is high then low. Each half lasts 50 ns, which is 3 clocks at 60 MHz | [UNH lab, 10BASE-T MAU](https://www.iol.unh.edu/sites/default/files/knowledgebase/ethernet/10basetmau.pdf), [fpga4fun](https://www.fpga4fun.com/10BASE-T3.html) |
| Frame | Seven 0x55, then 0xD5, then 64 to 1518 bytes, the last 4 being a CRC-32. At least 96 bit times of gap between frames | [Wikipedia, Ethernet frame](https://en.wikipedia.org/wiki/Ethernet_frame) |
| End of frame | High for about 3 bit times, then idle | fpga4fun |
| Idle | 0 V on the line, and a link pulse every 16 ms ± 8 ms | UNH lab |
| Link pulse | About 100 ns long | [TI DP83848 datasheet](https://ti.com/document-viewer/DP83848-EP/datasheet/normal-link-pulse-detection-and-generation-snls3414772) |
| Level | Peak difference between the two wires 2.2 to 2.8 V | UNH lab |
| Clock accuracy needed | Not found | |

## Prior art on the Raspberry Pi Pico

Its programmable I/O blocks use a 16-bit instruction with the same layout as ours: a 3-bit opcode, a 5-bit delay field and 8 bits of detail ([RP2040 datasheet, 3.4](https://datasheets.raspberrypi.com/rp2040/rp2040-datasheet.pdf)). Each block has 32 instructions of memory, shared by four engines ([MicroPython docs](https://docs.micropython.org/en/latest/rp2/tutorial/pio.html)).

- **Side-set:** up to 5 top bits of the delay field drive pins while the instruction does its main job. Each bit taken shortens the longest delay, and an optional "use side-set" bit costs one more. The datasheet's fast SPI sends one bit every two clocks (RP2040 datasheet, 3.5.1).
- **[Pico-10BASE-T](https://github.com/kingyoPiyo/Pico-10BASE-T):** sends only. The whole program is 3 instructions: it drives both wires at once through side-set and jumps on 2 data bits (`out pc, 2`). The processor does the Manchester encoding and the CRC-32. Hardware: 2 × 47 Ω and 1 × 470 Ω resistors; a pulse transformer is advised.
- **[Pico-PIO-USB](https://github.com/sekigon-gonnoc/Pico-PIO-USB):** low-speed and full-speed host, and full-speed device only; no low-speed device. It uses 32 instructions across 3 engines, and the engines do the 0-flips encoding on the way out and the decoding on the way in. D+ and D- are driven together through 2 side-set bits. The program files show no stuffing or checksums, so those are probably on the processor.

## Our chip's pins

- Tiny Tapeout's published 33 MHz output and 66 MHz input limits are for the SKY130 process ([GPIO spec](https://tinytapeout.com/specs/gpio/)). No IHP figure was found.
- IHP pad library in the local PDK (`sg13cmos5l_io`, slow corner, 3.0 V): even the weakest pad (4 mA) driving 12 pF switches in 17 ns. Ethernet's shortest pulse is 50 ns, so the pad is fast enough on paper. The delay through Tiny Tapeout's own routing to the pad is not known.
- Pad supply is 3.0 to 3.6 V (library corners), which meets USB's 2.8 V minimum for high.
