# SPDX-License-Identifier: Apache-2.0
# Chip-top test: programs go in through the temporary loader (src/project.v), and the engine's
# pins are checked from outside. Only top-level pins are used, so the same test runs on the
# gate-level netlist after a chip build (make GATES=yes).

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge

SCK, COPI, CS_N = 0, 1, 2           # ui_in bits
TX_FULL, RX_FULL, RUN = 1, 2, 3     # uo_out bits
HALF = 5                            # host SCK half period in clocks (5 MHz at 50 MHz)

# Assembled from firmware/*.asm by tools/soft_sim/engine.js (both use .div 31).
UART_TX = [0x4008, 0xC000, 0xA007, 0x4D00, 0x6C00, 0x0044, 0x4D08, 0x0001]
UART_RX = [0x2000, 0xB307, 0x8C00, 0x0042, 0xC001, 0x2008, 0x0000]
DIV = 31
BIT = 14 * DIV                      # clocks per UART bit: 434, about 115200 baud


def uo(dut, bit):
    return (int(dut.uo_out.value) >> bit) & 1


def line0(dut):
    """Level on engine pin 0 as a pull-up would see it: driven value, or 1 when let go."""
    return int(dut.uio_out.value) & 1 if int(dut.uio_oe.value) & 1 else 1


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.ena.value = 1
    dut.ui_in.value = 1 << CS_N
    dut.uio_in.value = 0xFF
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def spi(dut, data):
    """One host transfer, SPI mode 0, msb first. Returns the bytes read on CIPO."""
    got = []
    dut.ui_in.value = 0
    await ClockCycles(dut.clk, HALF)
    for b in data:
        r = 0
        for i in range(7, -1, -1):
            bit = (b >> i) & 1
            dut.ui_in.value = bit << COPI
            await ClockCycles(dut.clk, HALF)
            r = (r << 1) | uo(dut, 0)                  # host samples on the rising edge
            dut.ui_in.value = (bit << COPI) | (1 << SCK)
            await ClockCycles(dut.clk, HALF)
        got.append(r)
    dut.ui_in.value = 0
    await ClockCycles(dut.clk, HALF)
    dut.ui_in.value = 1 << CS_N
    await ClockCycles(dut.clk, HALF)
    return got


async def load(dut, words, div):
    await spi(dut, [3, 0])                             # stop
    words = words + [0] * (64 - len(words))            # reset does not clear memory: load all 64
    await spi(dut, [1] + [b for w in words for b in (w >> 8, w & 0xFF)])
    await spi(dut, [2, div >> 8, div & 0xFF])
    await spi(dut, [3, 1])                             # run
    assert uo(dut, RUN) == 1


async def wait_for(dut, cond, clocks, what):
    for _ in range(clocks):
        if cond():
            return
        await RisingEdge(dut.clk)
    raise AssertionError(f"timed out waiting for {what}")


async def uart_read(dut):
    await wait_for(dut, lambda: line0(dut) == 0, 40 * BIT, "a start bit")
    await ClockCycles(dut.clk, BIT // 2)
    assert line0(dut) == 0, "start bit too short"
    v = 0
    for i in range(8):
        await ClockCycles(dut.clk, BIT)
        v |= line0(dut) << i
    await ClockCycles(dut.clk, BIT)
    assert line0(dut) == 1, "no stop bit"
    return v


async def uart_send(dut, v):
    for level in [0] + [(v >> i) & 1 for i in range(8)] + [1]:
        dut.uio_in.value = 0xFE | level
        await ClockCycles(dut.clk, BIT)


@cocotb.test()
async def test_uart_send(dut):
    """uart_tx.asm: two host bytes come out of engine pin 0 as 8N1 UART."""
    await start(dut)
    await load(dut, UART_TX, DIV)
    await wait_for(dut, lambda: line0(dut) == 1 and int(dut.uio_oe.value) & 1, 4 * DIV, "idle high")

    async def read_two():
        return [await uart_read(dut), await uart_read(dut)]
    reader = cocotb.start_soon(read_two())

    await spi(dut, [4, 0x41])
    await wait_for(dut, lambda: uo(dut, TX_FULL) == 0, 4 * DIV, "pull to take the byte")
    await spi(dut, [4, 0x96])                          # queued while the first byte is on the wire
    assert uo(dut, TX_FULL) == 1
    assert await reader == [0x41, 0x96]


@cocotb.test()
async def test_uart_receive(dut):
    """uart_rx.asm: UART bytes on engine pin 0 reach the host through push and command 5."""
    await start(dut)
    await load(dut, UART_RX, DIV)
    await ClockCycles(dut.clk, 4 * DIV)
    for v in [0x01, 0xB4]:              # not palindromes: a reversed byte must fail
        await uart_send(dut, v)
        await wait_for(dut, lambda: uo(dut, RX_FULL) == 1, 4 * BIT, "push")
        assert (await spi(dut, [5, 0]))[1] == v
        assert uo(dut, RX_FULL) == 0
    assert int(dut.uio_oe.value) == 0, "the engine must never drive the receive pin"
