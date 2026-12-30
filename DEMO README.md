# Examples

## Tunnel runner

`html-tunnel-runner-demo.html` is a small browser game. Download it and open it, no build needed.

Hold the left or right arrow (or A/D, or either half of the screen) to roll the tunnel
and line up the gap in each wall with your ship. Space or tap starts.

The roll uses Math Box command `0x11` (read back with `0x15`/`0x16`) and the perspective
divide uses `0x14`. It runs a JavaScript port of `microcode/mathbox_asm.py`'s simulator,
with JavaScript standing in for the 6502 host and video hardware.

The microcode is embedded in the HTML. If you change `microcode/mathbox.uasm`, update
the `JT` and `UC` constants from the new `.hex` files.
