#!/usr/bin/env python3
"""
Atari Math Box Microcode Assembler & Cycle-Accurate Bit-Slice Simulator.

Assembles human-readable microcode (.uasm) into:
  - jump_table.hex  (32 x 8-bit command entry points)
  - microcode.hex   (256 x 38-bit microinstruction control words)

Also provides a cycle-accurate Python model of am2901_16bit + mathbox_sequencer
+ mathbox_top to verify every microcode routine bit-for-bit.
"""

import re
import sys
from pathlib import Path

SRC_MAP = {
    "AQ": 0, "AB": 1, "ZQ": 2, "ZB": 3,
    "ZA": 4, "DA": 5, "DQ": 6, "DZ": 7,
}

ALU_MAP = {
    "ADD": 0, "SUBR": 1, "SUBS": 2, "OR": 3,
    "AND": 4, "NOTRS": 5, "EXOR": 6, "EXNOR": 7,
}

DEST_MAP = {
    "QREG": 0, "NOP": 1, "RAMA": 2, "RAMF": 3,
    "RAMQD": 4, "RAMD": 5, "RAMQU": 6, "RAMU": 7,
}

CIN_MAP = {
    "0": 0, "1": 1, "FLGC": 2, "NFLGC": 3,
}

SHIFT_MAP = {
    "0": 0, "ZERO": 0,
    "ASR": 1,
    "LSR": 2,
    "SL0": 3,
    "SL1": 4,
    "SR_FLGC": 5,
    "SL_FLGC": 6,
    "1": 7, "ONES": 7,
}

DMUX_MAP = {
    "DIN_LO": 0, "DIN_HI": 1, "IMM_LO": 2, "IMM_HI": 3,
}

SEQ_MAP = {
    "NEXT": 0, "DONE": 1, "JMP": 2, "CALL": 3,
    "RET": 4, "LOAD_LC": 5, "DJNZ": 6, "JZ": 7,
    "JNZ": 8, "JNEG": 9, "JPOS": 10, "JC": 11,
    "JNC": 12, "JQ0": 13, "JNQ0": 14, "JFLGC": 15,
}

REG_MAP = {f"R{i}": i for i in range(16)}


def parse_int(val: str, labels: dict) -> int:
    if val in labels:
        return labels[val]
    return int(val, 0)


def assemble(uasm_path: Path, out_dir: Path):
    lines = uasm_path.read_text(encoding="utf-8").splitlines()
    labels = {}
    cmds = [0] * 32
    raw_insns = []

    # Pass 1: collect labels and .cmd directives
    pc = 0
    for lineno, raw in enumerate(lines, 1):
        line = raw.split(";")[0].split("//")[0].strip()
        if not line:
            continue
        if line.startswith(".cmd"):
            parts = line.split()
            if len(parts) != 3:
                raise ValueError(f"Line {lineno}: invalid .cmd directive: {raw}")
            cmd_idx = int(parts[1], 0)
            cmds[cmd_idx] = parts[2]
            continue
        if line.endswith(":"):
            lbl = line[:-1].strip()
            if lbl in labels:
                raise ValueError(f"Line {lineno}: duplicate label '{lbl}'")
            labels[lbl] = pc
            continue
        raw_insns.append((lineno, pc, line))
        pc += 1

    if pc > 256:
        raise ValueError(f"Microcode exceeds 256 words ({pc} used)")

    # Resolve command jump table
    jump_table = []
    for idx, entry in enumerate(cmds):
        if isinstance(entry, str):
            if entry not in labels:
                raise ValueError(f"Command 0x{idx:02X} references unknown label '{entry}'")
            jump_table.append(labels[entry])
        else:
            jump_table.append(entry)

    # Pass 2: encode 38-bit microinstructions
    ucode = [0] * 256
    for lineno, addr, line in raw_insns:
        fields = {
            "src": "DZ", "alu": "OR", "dest": "NOP",
            "a": "R0", "b": "R0", "cin": "0", "shift": "0",
            "dmux": "IMM_LO", "imm": "0", "seq": "NEXT",
            "target": None, "flag_we": "0", "res_we": "0",
        }
        for tok in line.split():
            if "=" not in tok:
                raise ValueError(f"Line {lineno}: expected key=val, got '{tok}'")
            k, v = tok.split("=", 1)
            k = k.lower()
            if k not in fields:
                raise ValueError(f"Line {lineno}: unknown field '{k}'")
            fields[k] = v

        src_v   = SRC_MAP[fields["src"].upper()]
        alu_v   = ALU_MAP[fields["alu"].upper()]
        dest_v  = DEST_MAP[fields["dest"].upper()]
        a_v     = REG_MAP[fields["a"].upper()]
        b_v     = REG_MAP[fields["b"].upper()]
        cin_v   = CIN_MAP[fields["cin"].upper()]
        shift_v = SHIFT_MAP[fields["shift"].upper()]
        dmux_v  = DMUX_MAP[fields["dmux"].upper()]
        seq_v   = SEQ_MAP[fields["seq"].upper()]
        flag_we = int(fields["flag_we"], 0)
        res_we  = int(fields["res_we"], 0)

        if fields["target"] is not None:
            imm8_v = parse_int(fields["target"], labels) & 0xFF
        else:
            imm8_v = parse_int(fields["imm"], labels) & 0xFF

        alu_i = (dest_v << 6) | (alu_v << 3) | src_v
        word = (
            (alu_i   << 0)  |
            (a_v     << 9)  |
            (b_v     << 13) |
            (cin_v   << 17) |
            (shift_v << 19) |
            (dmux_v  << 22) |
            (seq_v   << 24) |
            (imm8_v  << 28) |
            (flag_we << 36) |
            (res_we  << 37)
        )
        ucode[addr] = word

    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "jump_table.hex").write_text(
        "\n".join(f"{v:02X}" for v in jump_table) + "\n", encoding="utf-8"
    )
    (out_dir / "microcode.hex").write_text(
        "\n".join(f"{w:010X}" for w in ucode) + "\n", encoding="utf-8"
    )
    print(f"Assembled {pc}/256 microcode words -> {out_dir / 'microcode.hex'}")
    return jump_table, ucode


class MathBoxSim:
    """Cycle-accurate Python model matching rtl/mathbox_top.v."""

    def __init__(self, jump_table, ucode):
        self.jump_table = jump_table
        self.ucode = ucode
        self.ram = [0] * 16
        self.q = 0
        self.mb_result = 0
        self.flag_c = 0
        self.flag_z = 0
        self.flag_n = 0
        self.flag_v = 0
        self.din_latch = 0

    def run_cmd(self, cmd: int, data: int, max_cycles: int = 1000) -> int:
        self.din_latch = data & 0xFF
        upc = self.jump_table[cmd & 0x1F]
        stack = [0] * 4
        sp = 0
        lc = 0
        cycles = 0

        while cycles < max_cycles:
            cycles += 1
            w = self.ucode[upc]
            alu_i      = (w >> 0)  & 0x1FF
            reg_a      = (w >> 9)  & 0xF
            reg_b      = (w >> 13) & 0xF
            c_in_mode  = (w >> 17) & 0x3
            shift_mode = (w >> 19) & 0x7
            d_mux      = (w >> 22) & 0x3
            seq_op     = (w >> 24) & 0xF
            imm8       = (w >> 28) & 0xFF
            flag_we    = (w >> 36) & 0x1
            res_we     = (w >> 37) & 0x1

            dest_ctl = (alu_i >> 6) & 0x7
            alu_ctl  = (alu_i >> 3) & 0x7
            src_ctl  = (alu_i >> 0) & 0x7

            # D mux
            if d_mux == 0:   alu_d = self.din_latch
            elif d_mux == 1: alu_d = (self.din_latch << 8) & 0xFFFF
            elif d_mux == 2: alu_d = imm8
            else:            alu_d = (imm8 << 8) & 0xFFFF

            # C_in
            if c_in_mode == 0:   c_in = 0
            elif c_in_mode == 1: c_in = 1
            elif c_in_mode == 2: c_in = self.flag_c
            else:                c_in = 1 - self.flag_c

            ad = self.ram[reg_a]
            bd = self.ram[reg_b]

            if src_ctl == 0:   r, s = ad, self.q
            elif src_ctl == 1: r, s = ad, bd
            elif src_ctl == 2: r, s = 0, self.q
            elif src_ctl == 3: r, s = 0, bd
            elif src_ctl == 4: r, s = 0, ad
            elif src_ctl == 5: r, s = alu_d, ad
            elif src_ctl == 6: r, s = alu_d, self.q
            else:              r, s = alu_d, 0

            c_out = 0
            ovr = 0
            if alu_ctl in (0, 1, 2):
                if alu_ctl == 0:   aa, bb = r, s
                elif alu_ctl == 1: aa, bb = (~r) & 0xFFFF, s
                else:              aa, bb = r, (~s) & 0xFFFF
                sum15 = (aa & 0x7FFF) + (bb & 0x7FFF) + c_in
                c15 = (sum15 >> 15) & 1
                sum16 = ((aa >> 15) & 1) + ((bb >> 15) & 1) + c15
                f = ((sum16 & 1) << 15) | (sum15 & 0x7FFF)
                c_out = (sum16 >> 1) & 1
                ovr = c15 ^ c_out
            elif alu_ctl == 3: f = r | s
            elif alu_ctl == 4: f = r & s
            elif alu_ctl == 5: f = ((~r) & 0xFFFF) & s
            elif alu_ctl == 6: f = r ^ s
            else:              f = (~(r ^ s)) & 0xFFFF

            f_zero = 1 if f == 0 else 0
            f_neg = (f >> 15) & 1
            q0 = self.q & 1
            q15 = (self.q >> 15) & 1
            ram0 = f & 1

            # Shift mux
            ram_lsb_in = ram_msb_in = q_lsb_in = q_msb_in = 0
            if shift_mode == 1:
                ram_msb_in, q_msb_in = f_neg, ram0
            elif shift_mode == 2:
                ram_msb_in, q_msb_in = 0, ram0
            elif shift_mode == 3:
                ram_lsb_in, q_lsb_in = q15, 0
            elif shift_mode == 4:
                ram_lsb_in, q_lsb_in = q15, 1
            elif shift_mode == 5:
                ram_msb_in, q_msb_in = self.flag_c, ram0
            elif shift_mode == 6:
                ram_lsb_in, q_lsb_in = self.flag_c, self.flag_c
            elif shift_mode == 7:
                ram_lsb_in = ram_msb_in = q_lsb_in = q_msb_in = 1

            alu_y = ad if dest_ctl == 2 else f

            # Register updates
            if dest_ctl == 0:
                self.q = f
            elif dest_ctl in (2, 3):
                self.ram[reg_b] = f
            elif dest_ctl == 4:
                self.ram[reg_b] = (ram_msb_in << 15) | (f >> 1)
                self.q = (q_msb_in << 15) | (self.q >> 1)
            elif dest_ctl == 5:
                self.ram[reg_b] = (ram_msb_in << 15) | (f >> 1)
            elif dest_ctl == 6:
                self.ram[reg_b] = ((f << 1) & 0xFFFF) | ram_lsb_in
                self.q = ((self.q << 1) & 0xFFFF) | q_lsb_in
            elif dest_ctl == 7:
                self.ram[reg_b] = ((f << 1) & 0xFFFF) | ram_lsb_in

            if flag_we:
                self.flag_c, self.flag_z, self.flag_n, self.flag_v = c_out, f_zero, f_neg, ovr
            if res_we:
                self.mb_result = alu_y

            # Sequencer
            if seq_op == 0:   upc = (upc + 1) & 0xFF
            elif seq_op == 1: return cycles
            elif seq_op == 2: upc = imm8
            elif seq_op == 3:
                stack[sp] = (upc + 1) & 0xFF
                sp = (sp + 1) & 3
                upc = imm8
            elif seq_op == 4:
                sp = (sp - 1) & 3
                upc = stack[sp]
            elif seq_op == 5:
                lc = imm8 & 0x1F
                upc = (upc + 1) & 0xFF
            elif seq_op == 6:
                if lc != 0:
                    lc -= 1
                    upc = imm8
                else:
                    upc = (upc + 1) & 0xFF
            elif seq_op == 7:  upc = imm8 if f_zero else (upc + 1) & 0xFF
            elif seq_op == 8:  upc = imm8 if not f_zero else (upc + 1) & 0xFF
            elif seq_op == 9:  upc = imm8 if f_neg else (upc + 1) & 0xFF
            elif seq_op == 10: upc = imm8 if not f_neg else (upc + 1) & 0xFF
            elif seq_op == 11: upc = imm8 if c_out else (upc + 1) & 0xFF
            elif seq_op == 12: upc = imm8 if not c_out else (upc + 1) & 0xFF
            elif seq_op == 13: upc = imm8 if q0 else (upc + 1) & 0xFF
            elif seq_op == 14: upc = imm8 if not q0 else (upc + 1) & 0xFF
            elif seq_op == 15: upc = imm8 if self.flag_c else (upc + 1) & 0xFF

        raise RuntimeError(f"Timeout executing cmd 0x{cmd:02X}")

    def write_reg16(self, reg_idx: int, val: int):
        self.run_cmd(reg_idx * 2, val & 0xFF)
        self.run_cmd(reg_idx * 2 + 1, (val >> 8) & 0xFF)


def s16(x: int) -> int:
    x &= 0xFFFF
    return x - 0x10000 if (x & 0x8000) else x


def run_tests(jump_table, ucode):
    sim = MathBoxSim(jump_table, ucode)

    # 1. Test 16-bit register load & readback
    sim.write_reg16(0, 0x1234)
    assert sim.mb_result == 0x1234, f"Reg0 load failed: {sim.mb_result:#06x}"

    # 2. Test 8.8 fixed-point signed multiply (cmd 0x13): 1.5 * (-2.5) = -3.75
    sim.write_reg16(0, 0x0180)  # 1.5
    sim.write_reg16(1, 0xFD80)  # -2.5
    cyc = sim.run_cmd(0x13, 0)
    assert s16(sim.mb_result) == -0x03C0, f"Mul failed: {s16(sim.mb_result):#x}"
    print(f"[PASS] 8.8 Signed Multiply: 1.5 * -2.5 = -3.75 ({cyc} cycles)")

    # 3. Test 32/16 signed divide (cmd 0x14): (3.0 << 8) / 1.5 = 2.0
    sim.write_reg16(0, 0x0300)  # numerator (8.8)
    sim.write_reg16(1, 0x0180)  # denominator (8.8)
    cyc = sim.run_cmd(0x14, 0)
    assert s16(sim.mb_result) == 0x0200, f"Div failed: {s16(sim.mb_result):#x}"
    print(f"[PASS] 8.8 Signed Divide: 3.0 / 1.5 = 2.0 ({cyc} cycles)")

    # 4. Test 2D Rotate & Project (cmd 0x11):
    #    X' = (A*X - B*Y)>>8 + E, Y' = (B*X + A*Y)>>8 + F, result = (Y'<<8)/X'
    #    Let A=1.0 (0x0100), B=0.5 (0x0080), X=4.0 (0x0400), Y=2.0 (0x0200), E=1.0 (0x0100), F=1.0 (0x0100)
    #    X' = 4.0 - 1.0 + 1.0 = 4.0 (0x0400)
    #    Y' = 2.0 + 2.0 + 1.0 = 5.0 (0x0500)
    #    Y'/X' = 5.0 / 4.0 = 1.25 (0x0140)
    sim.write_reg16(0, 0x0100)  # A
    sim.write_reg16(1, 0x0080)  # B
    sim.write_reg16(2, 0x0100)  # E
    sim.write_reg16(3, 0x0100)  # F
    sim.write_reg16(4, 0x0400)  # X
    sim.write_reg16(5, 0x0200)  # Y
    cyc = sim.run_cmd(0x11, 0)
    assert s16(sim.mb_result) == 0x0140, f"Rotate+Project failed: {s16(sim.mb_result):#x}"
    sim.run_cmd(0x15, 0)
    assert s16(sim.mb_result) == 0x0400, f"X' readback failed: {s16(sim.mb_result):#x}"
    sim.run_cmd(0x16, 0)
    assert s16(sim.mb_result) == 0x0500, f"Y' readback failed: {s16(sim.mb_result):#x}"
    print(f"[PASS] 2D Rotate & Project: X'=4.0, Y'=5.0, Y'/X'=1.25 ({cyc} cycles)")

    # 5. Test Battlezone 2D Distance Approximation (cmd 0x1D + 0x1E):
    #    X0=10, X1=40 (dx=30), Y0=50, Y1=10 (dy=40)
    #    max(30,40) + 3/8 * min(30,40) = 40 + (3*30)//8 = 40 + 11 = 51 (true sqrt(30^2+40^2)=50!)
    sim.write_reg16(4, 10)   # X0
    sim.write_reg16(6, 40)   # X1
    sim.write_reg16(5, 50)   # Y0
    sim.write_reg16(7, 10)   # Y1
    sim.run_cmd(0x1D, 0)
    cyc = sim.run_cmd(0x1E, 0)
    assert sim.mb_result == 51, f"Distance failed: {sim.mb_result}"
    print(f"[PASS] Battlezone Distance (30,40) -> {sim.mb_result} ({cyc} cycles)")

    # 6. Test Self-Test signature (cmd 0x1F)
    sim.run_cmd(0x1F, 0x5A)
    assert sim.mb_result == 0xA55A, f"Self-test failed: {sim.mb_result:#06x}"
    print("[PASS] Self-Test signature = 0xA55A")


if __name__ == "__main__":
    base = Path(__file__).resolve().parent
    uasm = base / "mathbox.uasm"
    jt, uc = assemble(uasm, base)
    if "--test" in sys.argv:
        run_tests(jt, uc)
