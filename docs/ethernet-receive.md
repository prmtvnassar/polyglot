# Ethernet receive: what it would take

Research for task D-06, 2026-11-26, done by an AI research agent and checked against its sources. Every number below comes from a source in the list at the end, except lines marked "our arithmetic". Not built yet.

## What others did without an Ethernet chip

| Project | Front end | How it recovers the clock | Result |
| --- | --- | --- | --- |
| fpga4fun [1] | Capacitor, then two transistors; no transformer | 48 MHz samples. After an edge, ignore edges until a counter runs out; read the bit 3 counts (about 63 ns) after it | Captured a ping; CRC not checked |
| holysnippet, Raspberry Pi Pico [2][3][4] | Transformer, 82-120 ohm across it, 3.3k/2.7k bias, 100 pF-1 nF, 1k into a pin; no comparator. Transistor receivers "performed poorly at 3.3 V" | 120 MHz, 12 samples per bit: wait for an edge, sample 7 clocks later, wait for the opposite level | TCP at 5-7 Mbit/s with little retransmission. Sends link pulses only, never checks the partner's |
| kingyoPiyo Pico-10BASE-T [5] | Send only | | |
| PA3FWM, AVR at 20 MHz [6] | 2 x 68 ohm, biased, one digital input | Too slow for normal data; special frames only | "violates all standards" |
| Andrew Holme [8] | Jack with magnetics | Analog phase-locked loop | The hub only talks once it gets our link pulses |
| Zonenberg, FPGA [9] | FPGA differential input buffers as comparators | 4 samples per symbol (100BASE-TX) | Links to a laptop and a Cisco switch |

## What the standard asks of a receiver

- Accept ±13.5 ns jitter, 585 mV to 3.1 V; reject under 300 mV (squelch) [10][13].
- Link pulse timers: link lost after 50-150 ms without pulses; pulses 2-7 ms apart at the least, 25-150 ms at the most [10].
- End of frame: no mid-bit change for about 250 ns [13].
- The partner only sends to us if it sees our link pulses [8][10]. A partner that negotiates speed falls back to 10BASE-T half duplex when it sees plain link pulses ("parallel detection"), so we do not have to answer its fast link pulse bursts [11]. Full duplex is not possible that way [11][18].

## At our numbers (our arithmetic)

- One bit is 6 clocks at 60 MHz. The 2-flip-flop input delay is the same for every sample, so it cancels.
- Sampling 4 clocks after a mid-bit edge lands 67-83 ns after it; the target is 75 ns. With full ±13.5 ns jitter that leaves about 3 ns each side. fpga4fun's 48 MHz version works on real traffic with a similar window [1].
- Software cannot do it: holysnippet needs 3 instructions per bit at 120 MHz [3]. It needs a small hardware decoder.

## Proposal

1. **Board:** jack with magnetics, 100 ohm across the receive winding, centre tap biased to 1.65 V, and a fast comparator such as the TLV3501 (4.5 ns, about $2-3) [20][24] into one pin. Optional second comparator at about 450 mV as a squelch input.
2. **Chip:** a Manchester receive mode in the line coder: on a mid-bit edge, sample after N clocks (N adjustable 3-5, a calibration knob), ignore edges until then, end of frame after 12-15 clocks with no edge, then look for 0xD5 (or 0x2A, which means the pair is wired backwards). Under 30 flip-flops (our arithmetic).
3. **Program:** wait for a frame with a time limit of about 16 ms; on time-out send a link pulse; otherwise move bytes to the host until the end of frame. Half duplex: one engine sends and receives in turn.
4. **The host link is the real limit.** Bytes arrive every 48 clocks. A slow host needs a buffer of frame length x (1 - host rate / 1.25 MB/s): 949 bytes for a full frame at 0.47 MB/s, which does not fit (our arithmetic). So D-02 needs a link at line rate (for example 8 parallel pins) with a 4-8 byte queue, or we keep only the first bytes of each frame.

Risks, worst first: the 3 ns timing margin; the host link; keeping link pulses going while receiving; noise starting false frames without an analog squelch; unknown IHP pad protection without a comparator.

## Sources

1. https://www.fpga4fun.com/10BASE-T4.html
2. https://github.com/holysnippet/pico_eth_doc
3. https://github.com/holysnippet/pico_eth/blob/main/ethserdes.pio
4. https://hackaday.com/2022/12/03/bit-banging-bidirectional-ethernet-on-a-pi-pico/
5. https://github.com/kingyoPiyo/Pico-10BASE-T
6. https://www.pa3fwm.nl/projects/avreth/
7. https://github.com/cnlohr/espthernet
8. http://www.aholme.co.uk/Ethernet/EthernetRx.htm
9. https://mcfp.felk.cvut.cz/publicDatasets/pocorgtfo/contents/articles/17-05.pdf
10. https://www.iol.unh.edu/sites/default/files/testsuites/ethernet/CL14_MAU/MAU_Test_Suite_v5.2.pdf
11. https://www.iol.unh.edu/services/testing/ethernet/knowledgebase/Clause_28_Auto-Negotiation.pdf
12. https://www.ti.com/document-viewer/lit/html/SNLS638B/GUID-02EC4A6A-B7D7-45B8-AEAE-909D4E617FB9
13. https://www.manualslib.com/manual/77778/Intel-82555.html?page=26
18. https://en.wikipedia.org/wiki/Duplex_mismatch
20. https://www.ti.com/product/TLV3501
24. https://octopart.com/part/texas-instruments/TLV3501AIDBVR

Not found: the IEEE 802.3 clause 14 text itself (paywalled; the figures come from the UNH lab and PHY datasheets), a published minimum-oversampling analysis, IHP pad input limits.
