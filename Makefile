PYTHON ?= python
IVERILOG ?= iverilog
VVP ?= vvp

RTL = rtl/am2901.v rtl/am2901_16bit.v rtl/mathbox_sequencer.v rtl/mathbox_rom.v rtl/mathbox_top.v

.PHONY: all asm sim test clean

all: test

asm:
	$(PYTHON) microcode/mathbox_asm.py --test

sim: sim/tb_am2901.vvp sim/tb_mathbox.vvp
	$(VVP) sim/tb_am2901.vvp
	$(VVP) sim/tb_mathbox.vvp

sim/tb_am2901.vvp: rtl/am2901.v rtl/am2901_16bit.v sim/tb_am2901.v
	$(IVERILOG) -g2012 -Wall -o $@ $^

sim/tb_mathbox.vvp: $(RTL) sim/tb_mathbox.v microcode/jump_table.hex microcode/microcode.hex
	$(IVERILOG) -g2012 -Wall -o $@ $(RTL) sim/tb_mathbox.v

test: asm sim

clean:
	rm -f sim/*.vvp sim/*.vcd
