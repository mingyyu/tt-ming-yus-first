# SPDX-FileCopyrightText: © 2026 Ng Ming Yu
# SPDX-License-Identifier: Apache-2.0

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles

SEG7 = {
    "0": 0x3F,
    "1": 0x06,
    "2": 0x5B,
    "3": 0x4F,
    "4": 0x66,
    "5": 0x6D,
    "6": 0x7D,
    "7": 0x07,
    "8": 0x7F,
    "9": 0x6F,
    "A": 0x77,
    "b": 0x7C,
    "C": 0x39,
    "d": 0x5E,
    "E": 0x79,
    "F": 0x71,
    "G": 0x3D,
    "H": 0x76,
    "t": 0x78,
    "r": 0x50,
    "Y": 0x6E,
    "n": 0x54,
    "o": 0x5C,
    "-": 0x40,
    " ": 0x00,
}

HEX_TO_SEG = [
    SEG7["0"], SEG7["1"], SEG7["2"], SEG7["3"],
    SEG7["4"], SEG7["5"], SEG7["6"], SEG7["7"],
    SEG7["8"], SEG7["9"], SEG7["A"], SEG7["b"],
    SEG7["C"], SEG7["d"], SEG7["E"], SEG7["F"],
]


async def reset_dut(dut):
    clock = Clock(dut.clk, 1, unit="us")  # 1 MHz clock
    cocotb.start_soon(clock.start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)


async def set_ui(dut, value, wait_cycles=2500):
    dut.ui_in.value = value
    await ClockCycles(dut.clk, wait_cycles)


@cocotb.test()
async def test_reset_and_idle(dut):
    """Verify reset initialization, uio_oe direction, and idle Mode 0 outputs."""
    await reset_dut(dut)
    assert int(dut.uio_oe.value) == 0xFF, f"Expected uio_oe=0xFF, got {int(dut.uio_oe.value):#x}"
    assert int(dut.uo_out.value) == SEG7["-"], f"Expected '-', got {int(dut.uo_out.value):#x}"
    assert (int(dut.uio_out.value) >> 6) == 0, "Expected silent stereo audio at idle"


@cocotb.test()
async def test_mode0_synth_and_jukebox(dut):
    """Test Mode 00 live chiptune synth (A4 pitch + audio DAC) and 4-song jukebox."""
    await reset_dut(dut)

    # Live play A4 (439.5 Hz): ui_in = 0x0A
    await set_ui(dut, 0x0A)
    assert int(dut.uo_out.value) == SEG7["A"], f"Expected 'A', got {int(dut.uo_out.value):#x}"

    # Verify audio_r sigma-delta DAC + audio_l sub-octave toggle, and raw_sq ~440 Hz
    r_ones = 0
    l_ones = 0
    sq_rises = 0
    prev_sq = (int(dut.uio_out.value) >> 5) & 1
    cycles = 25000
    for _ in range(cycles):
        await ClockCycles(dut.clk, 1)
        val = int(dut.uio_out.value)
        r_ones += (val >> 7) & 1
        l_ones += (val >> 6) & 1
        sq = (val >> 5) & 1
        if sq == 1 and prev_sq == 0:
            sq_rises += 1
        prev_sq = sq

    assert 1000 < r_ones < cycles - 1000, f"Right DAC inactive: {r_ones}"
    assert 1000 < l_ones < cycles - 1000, f"Left sub-octave channel inactive: {l_ones}"
    freq_hz = sq_rises / (cycles * 1e-6)
    assert 425.0 <= freq_hz <= 455.0, f"Expected A4 ~440 Hz, got {freq_hz:.2f} Hz"

    # Live play sharp C#4: ui_in = 0x02 -> 'C.'
    await set_ui(dut, 0x02)
    assert int(dut.uo_out.value) == (SEG7["C"] | 0x80)

    # Jukebox Song 0 fast (Ode to Joy, step 0 = E4)
    await set_ui(dut, 0x24)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["E"]

    # Jukebox Song 1 fast (Never Gonna Give You Up, step 0 = A4 -> 'A')
    await set_ui(dut, 0x25)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["A"]

    # Advance 126 ms -> step 1 = B4 -> 'b'
    await ClockCycles(dut.clk, 126000)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["b"]


@cocotb.test()
async def test_mode1_reflex_game(dut):
    """Test Mode 01 Silicon Reflex: idle, false start, valid reaction, Gold medal, freeze."""
    await reset_dut(dut)

    # Enter Mode 01 (IDLE)
    await set_ui(dut, 0x40)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["r"]

    # Arm Quick Mode (ui[2]=1, ui[0]=1 -> 0x45)
    await set_ui(dut, 0x45)
    assert ((int(dut.uio_out.value) >> 3) & 1) == 1, "Expected WAIT indicator high"

    # Trigger False Start (release ui[0] early -> 0x44)
    await set_ui(dut, 0x44)
    assert int(dut.uo_out.value) == (SEG7["F"] | 0x80)
    assert ((int(dut.uio_out.value) >> 2) & 1) == 1, "Expected FOUL indicator high"

    # Re-arm immediately from FOUL (0x45) and poll for GO!
    await set_ui(dut, 0x45)
    go_seen = False
    for _ in range(300):
        await ClockCycles(dut.clk, 1000)
        if (int(dut.uio_out.value) & 0x01) == 1 and int(dut.uo_out.value) == 0xFF:
            go_seen = True
            break
    assert go_seen, "Timed out waiting for GO signal in Quick Mode"

    # React after 35 ms (< 200 ms -> Gold medal!)
    await ClockCycles(dut.clk, 35000)
    await set_ui(dut, 0x44)
    assert ((int(dut.uio_out.value) >> 1) & 1) == 1, "Expected GOLD indicator high"
    assert int(dut.uo_out.value) == (SEG7["0"] | 0x80), "Expected hundreds digit '0.'"

    # Freeze display (ui[1]=1 -> 0x46), wait 520 ms, confirm still frozen on '0.'
    await set_ui(dut, 0x46)
    await ClockCycles(dut.clk, 520000)
    assert int(dut.uo_out.value) == (SEG7["0"] | 0x80), "Expected display frozen on '0.'"


@cocotb.test()
async def test_mode2_dice_and_prng(dut):
    """Test Mode 10 unbiased polyhedral dice, coin, 8-ball, PRNG stream & tumble."""
    await reset_dut(dut)

    dice_specs = [
        (0, 0, 1, lambda v: SEG7["t"] if (v & 1) else SEG7["H"]),
        (1, 1, 4, lambda v: HEX_TO_SEG[v]),
        (2, 1, 6, lambda v: HEX_TO_SEG[v]),
        (3, 1, 8, lambda v: HEX_TO_SEG[v]),
        (4, 0, 9, lambda v: HEX_TO_SEG[v]),
        (5, 1, 12, lambda v: HEX_TO_SEG[v]),
        (6, 0, 15, lambda v: HEX_TO_SEG[v]),
        (7, 0, 5, lambda v: [SEG7["Y"], SEG7["n"], SEG7["A"], SEG7["C"], SEG7["d"], SEG7["o"]][v]),
    ]

    for die_sel, lo, hi, seg_fn in dice_specs:
        await set_ui(dut, 0x90 | die_sel)  # Instant mode
        uio = int(dut.uio_out.value)
        assert ((uio >> 4) & 1) == 1, f"Die {die_sel} did not settle in instant mode"
        val = uio & 0xF
        assert lo <= val <= hi, f"Die {die_sel} rolled out-of-range value {val}"
        assert int(dut.uo_out.value) == (seg_fn(val) | 0x80)

    # Roll d16 several times to confirm non-constant LFSR output and rng_bit activity
    seen = set()
    rng_bits = set()
    for i in range(10):
        roll_bit = 0x08 if (i % 2 == 0) else 0x00
        await set_ui(dut, 0x96 | roll_bit)
        uio = int(dut.uio_out.value)
        seen.add(uio & 0xF)
        rng_bits.add((uio >> 5) & 1)
    assert len(seen) >= 3, f"Expected varied d16 rolls, got {seen}"
    assert len(rng_bits) == 2, "Expected rng_bit to toggle"

    # Animated mode (ui[4]=0, d6 -> 0x82) should start tumbling (SETTLED == 0)
    await set_ui(dut, 0x82)
    assert ((int(dut.uio_out.value) >> 4) & 1) == 0, "Expected SETTLED=0 during tumble"


@cocotb.test()
async def test_mode3_bench_and_metronome(dut):
    """Test Mode 11 PWM, 250 kHz divider, silent mode, and 3/4 200 BPM metronome."""
    await reset_dut(dut)

    # 1. PWM 0% (0xC0)
    await set_ui(dut, 0xC0)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["0"]
    for _ in range(256):
        await ClockCycles(dut.clk, 1)
        uio = int(dut.uio_out.value)
        assert (uio & 0x03) == 0x02, "Expected pwm_main=0, ~pwm_main=1"

    # PWM ~53% (0xC8) + 1 kHz ref check
    await set_ui(dut, 0xC8)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["8"]
    pwm_ones = 0
    ref1k = set()
    for _ in range(2000):
        await ClockCycles(dut.clk, 1)
        uio = int(dut.uio_out.value)
        assert ((uio >> 1) & 1) == (1 - (uio & 1)), "Expected complemented PWM"
        pwm_ones += uio & 1
        ref1k.add((uio >> 5) & 1)
    assert 850 <= pwm_ones <= 1150, f"Expected ~50% PWM duty, got {pwm_ones}/2000"
    assert len(ref1k) == 2, "Expected 1 kHz reference to toggle"

    # PWM 100% (0xCF)
    await set_ui(dut, 0xCF)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["F"]
    for _ in range(256):
        await ClockCycles(dut.clk, 1)
        assert (int(dut.uio_out.value) & 0x03) == 0x01, "Expected pwm_main=1, ~pwm_main=0"

    # 2. Clock divider at 250 kHz (0xDF)
    await set_ui(dut, 0xDF)
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["F"]
    edges = [0, 0, 0, 0]
    prev = int(dut.uio_out.value) & 0xF
    for _ in range(64):
        await ClockCycles(dut.clk, 1)
        cur = int(dut.uio_out.value) & 0xF
        for b in range(4):
            if ((cur >> b) & 1) != ((prev >> b) & 1):
                edges[b] += 1
        prev = cur
    assert edges == [32, 16, 8, 4], f"Expected divider edges [32,16,8,4], got {edges}"

    # 3. Silent visual Metronome (0xE7: ui[4]=0 -> audio muted)
    await set_ui(dut, 0xE7)
    assert (int(dut.uio_out.value) >> 6) == 0, "Expected muted audio in silent metronome"

    # 4. Audible 3/4 Metronome at 200 BPM (0xFF -> 300 ms/beat, Beat 1 -> 2 -> 3 -> 1)
    await set_ui(dut, 0xFF)
    assert (int(dut.uio_out.value) & 0xF) == 0x1
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["1"]
    await ClockCycles(dut.clk, 305000)
    assert (int(dut.uio_out.value) & 0xF) == 0x2
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["2"]
    await ClockCycles(dut.clk, 305000)
    assert (int(dut.uio_out.value) & 0xF) == 0x4
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["3"]
    await ClockCycles(dut.clk, 305000)
    assert (int(dut.uio_out.value) & 0xF) == 0x1
    assert (int(dut.uo_out.value) & 0x7F) == SEG7["1"]
