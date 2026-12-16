"""Tests de latches.py y volcado.py: python3 -m unittest sw/interfaz/test_volcado.py"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from latches import IFID, IDEX, EXMEM, MEMWB, bits, num_bytes, decodificar  # noqa: E402
from volcado import decodificar_volcado, a_estado, ErrorVolcado              # noqa: E402


def empaquetar(campos, valores):
    """Inverso de decodificar: arma los bytes de un latch."""
    vector, pos = 0, 0
    for nombre, ancho in campos:
        vector |= valores.get(nombre, 0) << pos
        pos += ancho
    return vector.to_bytes(num_bytes(campos), "little")


def trama(estado=2, ciclos=20, pc=0x18, regs=None, memwb=None, mem=(), checksum_ok=True, marca=0xA5):
    regs = regs or [0] * 32
    t = bytes([marca, estado]) + ciclos.to_bytes(4, "little") + pc.to_bytes(4, "little")
    t += b"".join(r.to_bytes(4, "little") for r in regs)
    t += empaquetar(IFID, {}) + empaquetar(IDEX, {}) + empaquetar(EXMEM, {})
    t += empaquetar(MEMWB, memwb or {})
    t += len(mem).to_bytes(2, "little") + b"".join(w.to_bytes(4, "little") for w in mem)
    cs = 0
    for b in t:
        cs ^= b
    return t + bytes([cs if checksum_ok else cs ^ 1])


class TestLatches(unittest.TestCase):

    def test_anchos(self):
        self.assertEqual([bits(IFID), bits(IDEX), bits(EXMEM), bits(MEMWB)], [97, 194, 112, 107])
        self.assertEqual([num_bytes(IFID), num_bytes(IDEX), num_bytes(EXMEM), num_bytes(MEMWB)],
                         [13, 25, 14, 14])

    def test_ejemplo_latches_md(self):
        datos = empaquetar(IFID, {"valid": 1, "pc": 0x08, "pc4": 0x0C, "instr": 0x002081B3})
        self.assertEqual(list(datos[:4]), [0x11, 0x00, 0x00, 0x00])
        self.assertEqual(decodificar(IFID, datos),
                         {"valid": 1, "pc": 0x08, "pc4": 0x0C, "instr": 0x002081B3})


class TestVolcado(unittest.TestCase):

    def test_k_cero(self):
        regs = list(range(32))
        v = decodificar_volcado(trama(regs=regs, memwb={"valid": 1, "pc4": 0x18, "halt": 1}))
        self.assertEqual((v["estado"], v["ciclos"], v["pc"], v["k"]), (2, 20, 0x18, 0))
        self.assertEqual(v["regs"], regs)
        self.assertEqual(v["memwb"]["halt"], 1)
        estado = a_estado(v).splitlines()
        self.assertEqual(estado[:3], ["fin halt", "halt_pc 00000014", "x00 00000000"])
        self.assertEqual(estado[-2:], ["mem_k 000", "cycles 20"])

    def test_k_mayor_que_cero(self):
        t = trama(estado=3, mem=[6, 0, 0xDEADBEEF])
        self.assertEqual(len(t), 207 + 12)
        v = decodificar_volcado(t)
        self.assertEqual(v["mem"], [6, 0, 0xDEADBEEF])
        self.assertIn("mem 002 deadbeef", a_estado(v))
        self.assertTrue(a_estado(v).startswith("fin ilegal"))

    def test_errores(self):
        with self.assertRaises(ErrorVolcado):
            decodificar_volcado(trama(checksum_ok=False))
        with self.assertRaises(ErrorVolcado):
            decodificar_volcado(trama(marca=0x4B))
        with self.assertRaises(ErrorVolcado):
            decodificar_volcado(trama(mem=[1, 2])[:-5])     # trama cortada


if __name__ == "__main__":
    unittest.main()
