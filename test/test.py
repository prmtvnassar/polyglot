# SPDX-License-Identifier: Apache-2.0
"""Pin-only UART regression; also runs on the hardened netlist."""
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer

DIVISOR = 434
CLOCK_NS = 20


async def edge(dut):
    await RisingEdge(dut.clk)
    await Timer(2, unit="ns")  # Settle RTL/NBA and gate-netlist propagation.


def outputs(dut, tx, busy):
    assert int(dut.uo_out.value) == (busy << 1) | tx
    assert int(dut.uio_out.value) == 0
    assert int(dut.uio_oe.value) == 0


async def reset(dut):
    await FallingEdge(dut.clk)
    dut.rst_n.value = 0
    dut.uio_in.value = 0
    await edge(dut)
    outputs(dut, 1, 0)
    await FallingEdge(dut.clk)
    dut.rst_n.value = 1


async def launch(dut, byte):
    await FallingEdge(dut.clk)
    dut.ui_in.value = byte
    dut.uio_in.value = 1
    await edge(dut)
    outputs(dut, 0, 1)


async def check_frame(dut, byte, hold_send=False):
    """Check first and last clock of each independently constructed bit slot."""
    bits = [0] + [(byte >> i) & 1 for i in range(8)] + [1]
    for bit in bits:
        outputs(dut, bit, 1)
        await Timer((DIVISOR - 1) * CLOCK_NS, unit="ns")
        outputs(dut, bit, 1)
        await Timer(CLOCK_NS, unit="ns")
    outputs(dut, 1, 0)
    if not hold_send:
        await Timer(3 * CLOCK_NS, unit="ns")
        outputs(dut, 1, 0)


async def disturb_inputs(dut, byte):
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0
    dut.ui_in.value = byte ^ 255
    await Timer(2 * DIVISOR * CLOCK_NS, unit="ns")
    dut.uio_in.value = 255  # Busy requests and unused inputs must be harmless.
    await Timer(DIVISOR * CLOCK_NS, unit="ns")
    dut.uio_in.value = 0


@cocotb.test()
async def uart_pin_contract(dut):
    dut.clk.value = 0
    dut.rst_n.value = 0
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    cocotb.start_soon(Clock(dut.clk, CLOCK_NS, unit="ns").start())
    await reset(dut)

    for byte in (0x00, 0xFF, 0x55, 0xAA, 0x81, 0x7E, 0x01, 0x80):
        await launch(dut, byte)
        noise = cocotb.start_soon(disturb_inputs(dut, byte))
        await check_frame(dut, byte)
        await noise

    await launch(dut, 0x55)
    await check_frame(dut, 0x55, hold_send=True)
    await Timer(CLOCK_NS, unit="ns")
    await check_frame(dut, 0x55, hold_send=True)
    await FallingEdge(dut.clk)
    dut.uio_in.value = 0

    # Disabling selection must not truncate an accepted frame.
    dut.ena.value = 1
    await launch(dut, 0x96)
    dut.ena.value = 0
    await check_frame(dut, 0x96, hold_send=True)
    await Timer(2 * DIVISOR * CLOCK_NS, unit="ns")
    outputs(dut, 1, 0)
    dut.uio_in.value = 0
    dut.ena.value = 1

    await launch(dut, 0x00)
    await Timer(3 * DIVISOR * CLOCK_NS, unit="ns")
    await reset(dut)
    await launch(dut, 0xA5)
    dut.uio_in.value = 0
    await check_frame(dut, 0xA5)


@cocotb.test()
async def independent_uart_receiver(dut):
    """A receiver with its own baud/phase, not the transmitter counter."""
    dut.clk.value = 0
    dut.rst_n.value = 0
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    cocotb.start_soon(Clock(dut.clk, CLOCK_NS, unit="ns").start())
    await reset(dut)

    for period_scale in (0.98, 1.0, 1.02):
        for phase_ns in (0, CLOCK_NS * 0.7):
            for byte in (0x00, 0xFF, 0x55, 0xA6):
                await launch(dut, byte)
                dut.uio_in.value = 0
                # Independent nominal baud with +/-2% receiver bit period.
                bit_ns = 1e9 / 115200 * period_scale
                await Timer(bit_ns / 2 + phase_ns, unit="ns", round_mode="round")
                assert int(dut.uo_out.value) & 1 == 0
                received = 0
                for i in range(8):
                    await Timer(bit_ns, unit="ns", round_mode="round")
                    received |= (int(dut.uo_out.value) & 1) << i
                await Timer(bit_ns, unit="ns", round_mode="round")
                assert int(dut.uo_out.value) & 1 == 1, "bad stop bit"
                assert received == byte
                await Timer(2 * 1e9 / 115200, unit="ns", round_mode="round")
