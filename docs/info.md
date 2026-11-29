<!---
This file is used to generate your project datasheet.
-->

## How it works

**Silicon Pocket Studio** (`tt_um_mingyyu_pocket_studio`) is a 4-mode interactive digital ASIC designed for the Tiny Tapeout `gf180mcuD` (`1x1` tile) platform and clocked at **1 MHz**. It works standalone out of the box on the Tiny Tapeout demo board using the 8 DIP switches (`ui_in[7:0]`) and 7-segment display (`uo_out[7:0]`), while outputting chiptune audio and workbench test signals on `uio_out[7:0]`.

### Core Architecture
- **1 MHz Master Timebase & 2 ms Debouncer**: Synchronizes all 8 DIP switches and debounces mechanical switch bounce over a 2 ms window while generating `15 kHz`, `1 kHz`, `500 Hz`, `62.5 Hz`, `7.8 Hz`, and `~1 Hz` timing ticks.
- **15 kHz Concert-Pitch Chiptune Synthesizer (`audio_synth.v`)**: Uses a 12-bit phase accumulator (`3.6621 Hz/LSB`), selectable waveforms (25% NES pulse, warm triangle, 50% square), a 1-bit `-1 octave` sub-bass divider, an exponential AD decay envelope, and a 1 MHz 1st-order sigma-delta DAC on `uio_out[7]` (TT Audio PMOD compatible) plus a sub-octave / mirrored companion channel on `uio_out[6]`.
- **Human-Jitter-Stirred 12-bit Galois LFSR**: Continuously runs at 1 MHz and mixes every debounced switch edge into the feedback tap for unpredictable randomness.
- **Shared Register & Display Engine (`seg7_decoder.v`)**: Multiplexes the common-cathode 7-segment display (`uo_out[7:0] = {dp, g, f, e, d, c, b, a}`) and bidirectional indicator/output bus (`uio_out[5:0]`).

## Mode & Switch Reference

`ui_in[7:6]` selects the active mode:

| `ui_in[7:6]` | Mode | Summary |
| :---: | :--- | :--- |
| `00` | **Chiptune Synth & Jukebox** | Live 15-note concert-pitch instrument (`ui_in[3:0]`) or 4-song jukebox (`ui_in[5]=1`) with octave-bounce arpeggios and sub-octave bass |
| `01` | **Silicon Reflex Game** | Millisecond reaction timer (`001`–`999 ms`) with false-start foul detection, `< 200 ms` Gold Medal indicator, and display freeze |
| `10` | **Unbiased Dice & PRNG** | Rejection-sampled Coin, d4, d6, d8, d10, d12, d16, and Magic 8-Ball (`ui_in[2:0]`) with tumble animation |
| `11` | **Workbench Suite** | `ui_in[5:4]`: `00` 16-step PWM + breathing LED, `01` 16-rate `1 Hz–250 kHz` clock divider, `10`/`11` silent or audible `60–200 BPM` 4/4 & 3/4 metronome |

### Pinout Summary
- **Inputs (`ui_in[7:0]`)**:
  - `ui_in[7:6]`: Mode select (`00` Synth, `01` Reflex, `10` Dice, `11` Workbench)
  - `ui_in[5:0]`: Mode-specific controls
- **Outputs (`uo_out[7:0]`)**:
  - `uo_out[6:0]`: 7-segment segments `a`–`g` (active-HIGH common-cathode)
  - `uo_out[7]`: Decimal point (`dp`) — indicates sharp notes, beat flash, settled dice, or status markers
- **Bidirectional (`uio_out[7:0]`, `uio_oe = 0xFF`)**:
  - `uio_out[7]`: **Audio Mono / Main DAC** (1 MHz sigma-delta DAC, TT Audio PMOD compatible)
  - `uio_out[6]`: **Audio Sub-Octave / Companion** (sub-bass square wave or mirrored DAC)
  - `uio_out[5:0]`: Mode-specific digital outputs (VU meter, Reflex state/Gold LEDs, RNG bitstream, PWM, divided clocks `f..f/8`, metronome beat strobe)

## How to test

1. **Power up at 1 MHz**: Select the project on the Tiny Tapeout demo board with `clk = 1 MHz` (`1000000 Hz`) and pulse `rst_n` low then high.
2. **Mode `00` (Synth & Jukebox)**:
   - Set `ui_in[7:6] = 00`, `ui_in[5] = 0`, and flip `ui_in[3:0]` (`1`..`15`) to play `C4`–`E5` live (`ui_in[4]` toggles 25% pulse vs. triangle wave; `dp` lights for sharps).
   - Flip `ui_in[5] = 1` for the Jukebox: `ui_in[1:0]` selects *Ode to Joy* (`00`), *Never Gonna Give You Up* (`01`), *Twinkle* (`10`), or *Generative Pentatonic* (`11`); `ui_in[2]` doubles tempo; `ui_in[3]` enables octave-bounce arpeggio.
3. **Mode `01` (Silicon Reflex)**:
   - Set `ui_in[7:6] = 01` (display shows `r`). Flip `ui_in[0]` UP to arm (rotating spinner on 7-seg). Wait until the display flashes `8.` (and `uio_out[0]` goes HIGH), then flip `ui_in[0]` DOWN as fast as possible.
   - Your reaction time (`001`–`999 ms`) scrolls sequentially (`hundreds. -> tens -> ones`); scores under `200 ms` light the Gold Medal output (`uio_out[1]`) and play a fanfare chime. Flip `ui_in[1] = 1` to freeze the display on any digit, or `ui_in[2] = 1` for Quick Mode (`128`–`255 ms` wait). Releasing early triggers `F.` (Foul).
4. **Mode `10` (Unbiased Dice & PRNG)**:
   - Set `ui_in[7:6] = 10` and choose the die on `ui_in[2:0]`: `0` Coin (`H`/`t`), `1` d4, `2` d6, `3` d8, `4` d10 (`0`–`9`), `5` d12 (`1`–`C`), `6` d16 (`0`–`F`), `7` Magic 8-Ball (`Y`/`n`/`A`/`C`/`d`/`o`). Toggle `ui_in[3]` to re-roll; set `ui_in[4] = 1` for instant roll without tumble animation.
5. **Mode `11` (Workbench Suite)**:
   - `ui_in[5:4] = 00` (**PWM**): `ui_in[3:0]` sets 0%–100% duty on `uio_out[0]` (`~PWM` on `uio_out[1]`, 62.5 kHz PWM on `uio_out[2]`, breathing ramp on `uio_out[3]`).
   - `ui_in[5:4] = 01` (**Clock Divider**): `ui_in[3:0]` selects 16 exact rates (`1, 2, 5, 10, 25, 50, 100, 250 Hz` for `0`–`7` and `1..250 kHz` for `8`–`F`) on `uio_out[0]`, with `/2`, `/4`, `/8` on `uio_out[1..3]`.
   - `ui_in[5] = 1` (**Metronome**): `ui_in[1:0]` selects `60/75/90/100 BPM`, `ui_in[2]` doubles to `120/150/180/200 BPM`, `ui_in[3]` selects `4/4` (`0`) vs `3/4` (`1`) time signature, and `ui_in[4]` toggles silent visual (`0`) vs. audible clicks (`1`).

### RP2350 MicroPython Quick Bring-Up
```python
tt.shuttle.tt_um_mingyyu_pocket_studio.enable()
tt.clock_project_PWM(1_000_000)
tt.reset_project(True)
tt.reset_project(False)
tt.input_byte = 0x25  # Mode 00 Jukebox: Never Gonna Give You Up at fast tempo!
```

## External hardware

- **Optional — TT Audio PMOD (or piezo/RC filter)**: Plug into the bidirectional PMOD header (`uio_out[7]` for main sigma-delta audio, `uio_out[6]` for sub-octave bass/companion) to hear the chiptune synthesizer, game SFX, dice clicks, and metronome.
- **Optional — Logic Analyzer / Oscilloscope / LEDs**: Connect to `uio_out[5:0]` to inspect the PWM waveforms, divided clocks (`1 Hz`–`250 kHz`), PRNG bitstream, or status LEDs.
- **No external hardware required** for core operation: the Tiny Tapeout demo board's 8 DIP switches and 7-segment display work standalone.
