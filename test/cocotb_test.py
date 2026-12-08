# SPDX-License-Identifier: Apache-2.0
# Chip-top test: programs go in through the temporary loader (src/project.v), and the engine's
# pins are checked from outside. Only top-level pins are used, so the same test runs on the
# gate-level netlist after a chip build (make GATES=yes).

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge
from cocotb.utils import get_sim_time

CLK_PS = 16666                      # 60 MHz
SCK, COPI, CS_N = 0, 1, 2           # ui_in bits
TX_FULL, RX_FULL, RUN = 1, 2, 3     # uo_out bits
HALF = 5                            # host SCK half period in clocks (6 MHz at 60 MHz)

# Assembled from firmware/*.asm by tools/engine.js (both use .div 37).
UART_TX = [0x4008, 0xC000, 0xA007, 0x4D00, 0x6C00, 0x0044, 0x4D08, 0x0001]
UART_RX = [0x2000, 0xB307, 0x8C00, 0x0042, 0xC001, 0x2008, 0x0000]
DIV = 37
BIT = 14 * DIV                      # clocks per UART bit: 518, about 115200 baud


def uo(dut, bit):
    return (int(dut.uo_out.value) >> bit) & 1


def line0(dut):
    """Level on engine pin 0 as a pull-up would see it: driven value, or 1 when let go."""
    return int(dut.uio_out.value) & 1 if int(dut.uio_oe.value) & 1 else 1


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, CLK_PS, unit="ps").start())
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


# ---- instruction set v1 (docs/isa.md section 11), assembled from firmware/v1/*.asm by tools/engine.js ----
SPI_V1 = [0xEA10, 0x400B, 0xC004, 0x0084, 0x4003, 0xA007, 0xC000, 0x6109, 0x900A, 0x1047, 0xA107, 0x800A,
          0xC001, 0x0086, 0x0001]


def pin(dut, p):
    """Level on engine pin p as a pull-up would see it."""
    return (int(dut.uio_out.value) >> p) & 1 if (int(dut.uio_oe.value) >> p) & 1 else 1


async def host_send(dut, data):
    """Bytes for pull, one at a time: wait until the engine has taken the last one."""
    for b in data:
        await wait_for(dut, lambda: uo(dut, TX_FULL) == 0, 20000, "pull to take a byte")
        await spi(dut, [4, b])


@cocotb.test()
async def test_spi_15mhz(dut):
    """spi.asm: side-set clock at 15 MHz; a model peripheral answers on MISO (pin 2)."""
    await start(dut)
    await load(dut, SPI_V1, 1)
    answer, seen = 0xB4, []

    async def peripheral():
        cs_d, sck_d, k, o, rx = 1, 0, 0, 0, 0          # k: bits received, o: answer bit on MISO
        while True:
            await RisingEdge(dut.clk)
            cs, sck = pin(dut, 3), pin(dut, 0)
            if cs_d and not cs:
                k, o, rx = 0, 0, 0                      # selected: bit 7 of the answer goes out
            if not cs and not sck_d and sck:            # rising edge: sample MOSI
                rx = (rx << 1) | pin(dut, 1)
                k += 1
                if k == 8:
                    seen.append(rx)
            if not cs and sck_d and not sck:            # falling edge: next bit of the answer
                o = min(o + 1, 7)
            dut.uio_in.value = 0xFB | (((answer >> (7 - o)) & 1) << 2)
            cs_d, sck_d = cs, sck
    cocotb.start_soon(peripheral())
    for b in [0x1E, 0x96]:                              # one-byte transfers (the loader holds one byte); not palindromes
        await host_send(dut, [1, b])
        await wait_for(dut, lambda: uo(dut, RX_FULL) == 1, 2000, "push")
        assert (await spi(dut, [5, 0]))[1] == answer
        assert seen[-1] == b


# ---- translator: SPI in, UART out. Rohan's spi_to_uart (pins: sck 0, mosi 1, miso 2, cs 3, tx 4), ----
# ---- assembled by tools/engine.js. Word 12 is mov osr, isr.                                     ----
SPI_TO_UART = [0x4000, 0x4001, 0x400B, 0x400C, 0x4003, 0xA007, 0x4101, 0x4108, 0x810A, 0x4000, 0x0046, 0x400B,
               0xE330, 0x5304, 0x7384, 0x530C, 0x0004]


@cocotb.test()
@cocotb.parametrize(div=[1, 26])
async def test_spi_to_uart(dut, div):
    """Bytes read from an SPI device come out on UART pin 4, with no host after start."""
    sent = [0x4B, 0x13, 0x80, 0x01, 0xFE, 0x00, 0xFF]
    bit = 20 * div                                      # clocks per UART bit
    await start(dut)

    async def device():   # SPI mode 0: one byte per select, highest bit first, MISO moves when SCK falls
        answers, cs_d, sck_d, byte, k = iter(sent), 1, 1, 0, -1
        while True:
            await RisingEdge(dut.clk)
            cs, sck = pin(dut, 3), pin(dut, 0)
            if cs_d and not cs:
                byte, k = next(answers, 0xFF), 7
            elif not cs and sck_d and not sck:
                k -= 1
            miso = (byte >> k) & 1 if not cs and k >= 0 else 1
            dut.uio_in.value = 0xFB | (miso << 2)
            cs_d, sck_d = cs, sck

    async def uart():     # 8N1, lowest bit first
        got, starts = [], []
        for _ in sent:
            await wait_for(dut, lambda: pin(dut, 4) == 0, 20000 + 300 * div, "a start bit")
            starts.append(get_sim_time(unit="ps"))
            await ClockCycles(dut.clk, bit // 2)
            assert pin(dut, 4) == 0, "start bit too short"
            v = 0
            for i in range(8):
                await ClockCycles(dut.clk, bit)
                v |= pin(dut, 4) << i
            dut._log.info(f"UART byte {v:02X}")
            await ClockCycles(dut.clk, bit)
            assert pin(dut, 4) == 1, "no stop bit"
            got.append(v)
        return got, [(b - a) / CLK_PS for a, b in zip(starts, starts[1:])]

    cocotb.start_soon(device())                         # both listen before the program starts
    reader = cocotb.start_soon(uart())
    await load(dut, SPI_TO_UART, div)
    got, gaps = await reader
    dut._log.info(f"clocks between start bits: {gaps}")
    assert got == sent
    assert gaps == [269 * div] * (len(sent) - 1)
    assert uo(dut, TX_FULL) == 0 and uo(dut, RX_FULL) == 0, "a translator never uses the host bytes"
