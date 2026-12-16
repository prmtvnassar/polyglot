# How translation and mov work

Learning notes for Youssef, 1 December 2026.

Status: checked against `pivoted-main` at `ae660ef`. Register-to-register `mov` is a proposed addition. The current chip and assembler implement immediate forms such as `mov osr, 150`, but not `mov osr, isr`. Nothing in this explanation changes the RTL or implements the proposed instruction.

## 1. What is the translator core?

It is our existing programmable engine running a program that receives information using one protocol and sends it using another. There is no separate SPI-to-UART hardware block.

The hardware knows how to read pins, drive pins, shift bits, wait, count and jump. The program combines those operations to make a protocol. A translation program combines a receiving sequence with a transmitting sequence and passes data between them.

For example, an SPI sensor sends a byte. Our engine collects that byte, then sends the same byte over UART to a computer. SPI and UART use different electrical timing and framing, but they can carry the same eight bits of information.

The engine is the machinery. The loaded program decides what the machinery does.

## 2. What are the registers for?

A register is a small piece of storage inside the chip. Think of each register as a labelled box with specific connections.

| Register | Plain meaning | What the current engine uses it for |
| --- | --- | --- |
| ISR | Input shift register: received bits collect here | Each `in` adds a sampled pin bit; `push` sends its contents to the host and clears it |
| OSR | Output shift register: bits waiting to be sent | Each `out` sends one end bit and shifts the remaining bits along |
| x, y | Working registers, currently used as counters | Hold constants or host-supplied counts; conditional jumps can count them down |
| b | A one-bit flag | Holds the latest sampled bit, or the result of a timed wait; a jump can test it |

The ISR and OSR are separate. Having data in ISR does not automatically put it in OSR.

This separation is useful: receiving data need not overwrite data that is waiting to be transmitted. But we need a way to connect the boxes when a program wants to forward information.

## 3. What is missing today?

Today, input data has a route to the host, and host data has a route to the output:

```mermaid
flowchart LR
    A[Input pin] -->|in| B[ISR]
    B -->|push| C[Host]
    C -->|pull| D[OSR]
    D -->|out| E[Output pin]
```

There is no ordinary register-to-register instruction connecting ISR directly to OSR. A host can read a received byte and send it back for output, but then the host is relaying the payload. Our first translation demonstration should keep that payload inside the engine.

The planned `mov osr, isr` supplies that internal connection. The convention is destination first, source second: copy the contents of ISR into OSR.

It should copy the value without clearing ISR. It should also tell the existing output-bit counter that OSR contains eight bits ready to send. That counter behavior matters because repeated output uses it to know when to finish.

This does not require a new byte of storage. Both registers already exist. The added hardware selects a source value and enables the chosen destination to load it. That selector is called a multiplexer, or mux. Its area and timing still need measurement after implementation.

## 4. Follow one byte through SPI-to-UART

Suppose an SPI sensor returns `0x96`, the eight-bit value `10010110`.

| Step | What the engine does | Where the payload is |
| --- | --- | --- |
| 1 | Select the sensor and generate SPI clocks | The sensor is presenting response bits on MISO |
| 2 | Sample eight response bits, accounting for input synchronization delay | ISR contains `0x96` |
| 3 | Finish the SPI transaction as required by the device | ISR still contains `0x96` |
| 4 | Execute the proposed `mov osr, isr` | ISR and OSR both contain `0x96`; OSR is ready to send eight bits |
| 5 | Drive a UART start bit | OSR holds the payload |
| 6 | Send the eight UART data bits at the selected baud rate | OSR shifts as the bits leave |
| 7 | Drive the UART stop bit | The receiving computer reconstructs `0x96` |

SPI can collect the byte most-significant bit first, while UART sends it least-significant bit first. The stored value stays `0x96`; the input and output instructions select the order of the bits on each wire.

`mov` does not generate a UART start bit, clock the sensor, or select a baud rate. Those jobs belong to the surrounding program. It also does not change the sensor reading into text: reporting the characters `150` would require additional conversion logic or host software.

The host may still load the program, configure timing and supply SPI command or dummy bytes. It just does not have to receive and resend the sensor's payload byte.

The host's SPI loader is a different interface from the SPI bus generated on the engine pins. The first loads and controls the chip; the second is the protocol our program is implementing.

## 5. Is mov itself the best use case?

Translation is the use case. Moving data is the capability that enables it.

The most valuable first example is ISR to OSR, because it connects receiving to transmitting. A general register-copy operation can serve other programs too:

| Copy | What it could let a program do |
| --- | --- |
| ISR to OSR | Forward a received byte using another protocol |
| ISR to x or y | Use a received length field to control a loop |
| OSR to x or y | Preserve host data in a working register before output shifts it away |
| An eight-bit register to b | Branch on a selected interpretation of that value; the exact one-bit conversion must be agreed first |
| A working register to OSR | Send a value retained earlier in the transaction |

These are proposed capabilities, not current implemented transfers. In particular, copying a byte into `b` needs a clear rule: taking its lowest bit and testing whether the whole byte is nonzero are different operations.

The name `mov` is conventional; despite the name, it normally means a copy. Calling it `copy` would not change the hardware. The behavior and its usefulness to programs matter more than the name.

## 6. Would a different instruction be better?

We could instead extend `out` so it can transmit directly from ISR. That solves one forwarding case, but does not let a received length become a counter or let other registers exchange data.

We could merge the input and output registers. That saves some storage, but receiving would overwrite the same storage used for transmitting. Keeping separate registers and adding a copy preserves more programming options.

For our current goal, register-to-register `mov` is a strong next addition: it addresses the demonstrated data-transfer gap and can be reused across many protocols. This is an architectural judgment, not a measured claim that its physical implementation beats every possible alternative.

It also does not require a new top-level opcode. Opcode 7 already implements `ctl`, and reserved sub-operations remain available. Choosing an encoding inside that space is separate from deciding what the operation should do.

The existing immediate form illustrates the difference:

- `mov osr, 150`: load the number 150 written into the program. This exists today.
- `mov osr, isr`: load whatever byte was actually received. This is the proposed addition.

The second makes the output depend on live information, rather than a fixed constant or a byte relayed by the host.

## 7. What mov does not solve

`mov` connects storage. It does not add more storage, simultaneous execution, an arithmetic unit, or automatic protocol understanding.

The first bridge can receive one transaction and then transmit its result. An uninterrupted fast input stream feeding a slower output eventually needs buffering or flow control, regardless of whether register copying is available.

The combined program must also fit 64 slots and use compatible timing. Our current engine has one externally configured divider; combining two separately working programs means finding one divider and a valid schedule for both. Their pin assignments and side-set behavior must work together too.

An important integration detail: the existing SPI program uses `push`, which clears ISR. A translation program must copy or otherwise preserve the received value before it is cleared.

There is still no native XOR or general-purpose addition instruction. Register copying does not automatically provide checksums, arbitrary data conversion, or every operation a complicated protocol might require.

## 8. Where the compiler fits

The hardware executes instructions. The compiler would choose those instructions and their timing from a higher-level description.

For a translation description, the compiler eventually needs to coordinate receiving, keeping the payload, transferring it between registers, and transmitting it with the destination protocol's framing. It must account for the shared divider, input latency, instruction limits and available storage.

Our immediate proof is smaller: a handwritten program receives a known byte over SPI and emits that same byte over UART, first in the models and RTL, then on the board. Once that works, the compiler can automate a behavior we have already demonstrated.

## The two decisions to make with Rohan

1. Which registers should be able to copy values to which other registers?
2. After a copy, what must happen so the destination is ready to use, while the source is preserved?

The first required transfer is received byte to transmit register. Preparing OSR for eight output bits is part of making that transfer useful.
