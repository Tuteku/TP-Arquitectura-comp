"""Tests del modelo de referencia: python3 -m unittest sw/modelo/test_modelo.py"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from modelo import Modelo, ErrorAcceso, EBREAK  # noqa: E402


# Codificadores mínimos para escribir los programas sin calcular hex a mano
def r(f7, rs2, rs1, f3, rd):
    return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | 0x33

def i(op, imm, rs1, f3, rd):
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | op

def s(imm, rs2, rs1, f3):
    imm &= 0xFFF
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1F) << 7) | 0x23

def b(imm, rs2, rs1, f3):
    imm &= 0x1FFF
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | \
           (f3 << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | 0x63

def jal(imm, rd):
    imm &= 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 1) << 20) | \
           (((imm >> 12) & 0xFF) << 12) | (rd << 7) | 0x6F

def addi(rd, rs1, imm): return i(0x13, imm, rs1, 0, rd)
def lui(rd, imm20):     return (imm20 << 12) | (rd << 7) | 0x37


def correr(programa, max_instr=1000):
    m = Modelo(programa)
    m.correr(max_instr)
    return m


class TestModelo(unittest.TestCase):

    def test_tipo_r(self):
        m = correr([addi(1, 0, -7), addi(2, 0, 3),
                    r(0, 2, 1, 0, 3),       # add  -4
                    r(0x20, 2, 1, 0, 4),    # sub  -10
                    r(0, 2, 1, 1, 5),       # sll  -56
                    r(0, 2, 1, 2, 6),       # slt  1
                    r(0, 2, 1, 3, 7),       # sltu 0
                    r(0, 2, 1, 4, 8),       # xor
                    r(0, 2, 1, 5, 9),       # srl
                    r(0x20, 2, 1, 5, 10),   # sra  -1
                    r(0, 2, 1, 6, 11),      # or
                    r(0, 2, 1, 7, 12),      # and
                    EBREAK])
        x = m.regs
        self.assertEqual(x[3:13], [0xFFFFFFFC, 0xFFFFFFF6, 0xFFFFFFC8, 1, 0,
                                   0xFFFFFFFA, 0x1FFFFFFF, 0xFFFFFFFF, 0xFFFFFFFB, 1])
        self.assertEqual((m.fin, m.halt_pc), ("halt", 48))

    def test_tipo_i_y_lui(self):
        m = correr([addi(1, 0, -1),
                    i(0x13, 5, 1, 2, 2),        # slti  1
                    i(0x13, 5, 1, 3, 3),        # sltiu 0
                    i(0x13, 0xF0, 1, 4, 4),     # xori
                    i(0x13, 4, 1, 1, 5),        # slli
                    i(0x13, 28, 1, 5, 6),       # srli
                    i(0x13, 0x400 | 28, 1, 5, 7),  # srai
                    lui(8, 0x12345), addi(8, 8, 0x678),
                    lui(9, 0x12346), addi(9, 9, -0x800),   # parte baja >= 0x800
                    EBREAK])
        x = m.regs
        self.assertEqual(x[2:8], [1, 0, 0xFFFFFF0F, 0xFFFFFFF0, 0xF, 0xFFFFFFFF])
        self.assertEqual(x[8], 0x12345678)
        self.assertEqual(x[9], 0x12345800)

    def test_memoria(self):
        m = correr([lui(1, 0x80F0F), addi(1, 1, 0x7FF),    # x1 = 0x80F0F7FF
                    s(0, 1, 0, 2),                         # sw en 0
                    s(5, 1, 0, 0),                         # sb en 5
                    s(10, 1, 0, 1),                        # sh en 10
                    i(0x03, 0, 0, 0, 2),                   # lb  0  -> 0xFFFFFFFF
                    i(0x03, 0, 0, 4, 3),                   # lbu 0  -> 0xFF
                    i(0x03, 2, 0, 1, 4),                   # lh  2  -> 0xFFFF80F0
                    i(0x03, 2, 0, 5, 5),                   # lhu 2  -> 0x80F0
                    i(0x03, 4, 0, 2, 6),                   # lw  4
                    EBREAK])
        self.assertEqual(m.regs[2:7], [0xFFFFFFFF, 0xFF, 0xFFFF80F0, 0x80F0, 0x0000FF00])
        self.assertEqual(m.k, 3)
        self.assertEqual(m.palabra(2), 0xF7FF0000)

    def test_saltos(self):
        m = correr([addi(1, 0, 1),
                    b(8, 0, 1, 0),          # beq no tomado
                    b(8, 0, 1, 1),          # bne tomado -> 16
                    addi(2, 0, 99),         # saltada
                    jal(12, 3),             # 16: jal -> 28, x3 = 20
                    addi(5, 0, 7),          # 20: al volver
                    EBREAK,                 # 24
                    i(0x67, 0, 3, 0, 4),    # 28: jalr x4, 0(x3) -> 20
                    ])
        self.assertEqual(m.regs[2:6], [0, 20, 32, 7])
        self.assertEqual(m.halt_pc, 24)

    def test_x0(self):
        m = correr([addi(0, 0, 5), lui(0, 1), jal(4, 0), EBREAK])
        self.assertEqual(m.regs[0], 0)

    def test_sin_halt(self):
        m = correr([addi(1, 0, 1)])
        self.assertEqual((m.fin, m.halt_pc), ("ilegal", 4))

    def test_ilegales(self):
        for instr in (r(0x20, 2, 1, 1, 3),      # sll con funct7 0100000
                      i(0x03, 0, 0, 3, 1),      # load funct3 011
                      b(8, 0, 0, 4),            # blt
                      0x00000073):              # ecall
            self.assertEqual(correr([instr]).fin, "ilegal")

    def test_bucle_infinito(self):
        m = correr([jal(0, 0)], max_instr=50)
        self.assertEqual((m.fin, m.halt_pc), ("timeout", 0))

    def test_desalineado(self):
        with self.assertRaises(ErrorAcceso):
            correr([i(0x03, 2, 0, 2, 1)])                   # lw en 2
        with self.assertRaises(ErrorAcceso):
            correr([addi(1, 0, 6), i(0x67, 0, 1, 0, 0)])    # fetch en 6
        with self.assertRaises(ErrorAcceso):
            correr([lui(1, 1), s(0, 0, 1, 2)])              # sw en 0x1000

    def test_estado(self):
        m = correr([addi(1, 0, 6), s(0, 1, 0, 2), EBREAK])
        lineas = m.estado().splitlines()
        self.assertEqual(lineas[:3], ["fin halt", "halt_pc 00000008", "x00 00000000"])
        self.assertEqual(lineas[-2:], ["mem_k 001", "mem 000 00000006"])


if __name__ == "__main__":
    unittest.main()
