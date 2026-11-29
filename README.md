![](../../workflows/gds/badge.svg) ![](../../workflows/docs/badge.svg) ![](../../workflows/test/badge.svg) ![](../../workflows/fpga/badge.svg)

# Silicon Pocket Studio (`tt_um_mingyyu_pocket_studio`)

A 4-mode interactive Tiny Tapeout ASIC targeting `gf180mcuD` (`1x1` tile, 1 MHz clock):

1. **Mode `00` — Chiptune Synth & 4-Song Jukebox**: Play 15 concert-pitch notes live or listen to 4 built-in tunes (*Ode to Joy*, *Never Gonna Give You Up*, *Twinkle*, and *Generative Pentatonic*) with octave-bounce arpeggios, sub-octave bass, and 1 MHz sigma-delta audio (`uio_out[7]`, TT Audio PMOD compatible).
2. **Mode `01` — Silicon Reflex**: Millisecond-accurate reaction-time game (`001`–`999 ms`) with false-start foul detection, `< 200 ms` Gold Medal fanfare, and display freeze.
3. **Mode `10` — Unbiased Polyhedral Dice & PRNG**: Rejection-sampled Coin, d4, d6, d8, d10, d12, d16, and Magic 8-Ball powered by a human-jitter-stirred 12-bit Galois LFSR.
4. **Mode `11` — Workbench Suite**: 16-step PWM + breathing LED generator, 16-rate precision clock divider (`1 Hz`–`250 kHz` + `/2, /4, /8`), and 8-tempo (`60`–`200 BPM`) `4/4` & `3/4` musician's metronome.

- [Read the full project documentation](docs/info.md)

## Resources

- [Tiny Tapeout FAQ](https://tinytapeout.com/faq/)
- [Tiny Tapeout Pinout Standards](https://tinytapeout.com/specs/pinouts/)
- [TT Audio PMOD](https://github.com/MichaelBell/tt-audio-pmod)
