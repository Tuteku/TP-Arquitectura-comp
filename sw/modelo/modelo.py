"""Modelo de referencia del procesador (verificacion.md).

Ejecuta un .hex instrucción por instrucción, sin pipeline, y escribe el estado
final en el formato de verificacion.md. También se puede usar como biblioteca:

    m = Modelo(palabras)
    while m.fin is None:
        m.paso()
"""

import argparse
import sys

PALABRAS = 256          # IMEM y DMEM de 1 KiB (D1)
EBREAK = 0x00100073     # HALT (D9)
MASK = 0xFFFFFFFF


class ErrorAcceso(Exception):
    """Acceso desalineado o fuera de la memoria (D3)."""


def con_signo(valor, bits):
    """Interpreta los `bits` bajos de `valor` como un entero con signo."""
    valor &= (1 << bits) - 1
    return valor - (1 << bits) if valor >> (bits - 1) else valor


def leer_hex(ruta):
    """Lee un .hex (una palabra por línea) y completa con ceros hasta 256."""
    with open(ruta) as f:
        palabras = [int(l, 16) for l in f if l.strip()]
    if len(palabras) > PALABRAS:
        raise ValueError(f"el programa tiene {len(palabras)} palabras (máximo {PALABRAS})")
    return palabras + [0] * (PALABRAS - len(palabras))


class Modelo:
    def __init__(self, programa):
        self.imem = list(programa) + [0] * (PALABRAS - len(programa))
        self.dmem = bytearray(4 * PALABRAS)
        self.regs = [0] * 32
        self.pc = 0
        self.k = 0              # uno más que la palabra más alta escrita
        self.fin = None         # None, "halt", "ilegal" o "timeout"
        self.halt_pc = 0
        self.instrucciones = 0

    # ---------------- Memoria de datos ----------------

    def _direccion(self, addr, tam):
        if addr % tam:
            raise ErrorAcceso(f"acceso desalineado de {tam} bytes en {addr:#x} (pc {self.pc:#x})")
        return addr & 0x3FF     # los bits por encima del 9 se ignoran (D3)

    def cargar(self, addr, tam, signo):
        a = self._direccion(addr, tam)
        valor = int.from_bytes(self.dmem[a:a + tam], "little")
        return con_signo(valor, 8 * tam) & MASK if signo else valor

    def guardar(self, addr, tam, valor):
        if addr >= 4 * PALABRAS:
            raise ErrorAcceso(f"escritura fuera de 1 KiB en {addr:#x} (pc {self.pc:#x})")
        a = self._direccion(addr, tam)
        self.dmem[a:a + tam] = (valor & ((1 << 8 * tam) - 1)).to_bytes(tam, "little")
        self.k = max(self.k, a // 4 + 1)

    # ---------------- Ejecución ----------------

    def paso(self):
        """Ejecuta una instrucción. Devuelve False si el programa ya terminó."""
        if self.fin is not None:
            return False
        if self.pc % 4:
            raise ErrorAcceso(f"fetch desalineado en {self.pc:#x}")

        instr = self.imem[(self.pc >> 2) % PALABRAS]
        opcode = instr & 0x7F
        rd = (instr >> 7) & 0x1F
        f3 = (instr >> 12) & 0x7
        rs1 = self.regs[(instr >> 15) & 0x1F]
        rs2 = self.regs[(instr >> 20) & 0x1F]
        f7 = instr >> 25
        imm_i = con_signo(instr >> 20, 12)
        imm_s = con_signo((f7 << 5) | rd, 12)
        imm_b = con_signo(((instr >> 31) << 12) | (((instr >> 7) & 1) << 11) |
                          (((instr >> 25) & 0x3F) << 5) | (((instr >> 8) & 0xF) << 1), 13)
        imm_j = con_signo(((instr >> 31) << 20) | (((instr >> 12) & 0xFF) << 12) |
                          (((instr >> 20) & 1) << 11) | (((instr >> 21) & 0x3FF) << 1), 21)

        pc_sig = (self.pc + 4) & MASK
        res = None              # valor a escribir en rd

        if opcode == 0x33 and (f7 == 0 or (f7 == 0x20 and f3 in (0, 5))):     # tipo R
            res = self._alu(f3, f7 == 0x20, rs1, rs2)
        elif opcode == 0x13 and (f3 not in (1, 5) or f7 == 0 or (f3 == 5 and f7 == 0x20)):
            if f3 in (1, 5):                                            # shifts
                res = self._alu(f3, f7 == 0x20, rs1, (instr >> 20) & 0x1F)
            else:
                res = self._alu(f3, False, rs1, imm_i & MASK)
        elif opcode == 0x03 and f3 in (0, 1, 2, 4, 5):                  # loads
            tam = 1 << (f3 & 3)
            res = self.cargar((rs1 + imm_i) & MASK, tam, f3 < 4)
        elif opcode == 0x23 and f3 <= 2:                                # stores
            self.guardar((rs1 + imm_s) & MASK, 1 << f3, rs2)
        elif opcode == 0x63 and f3 in (0, 1):                           # beq, bne
            if (rs1 == rs2) != (f3 == 1):
                pc_sig = (self.pc + imm_b) & MASK
        elif opcode == 0x6F:                                            # jal
            res = pc_sig
            pc_sig = (self.pc + imm_j) & MASK
        elif opcode == 0x67:                                            # jalr
            res = pc_sig
            pc_sig = (rs1 + imm_i) & MASK & ~1
        elif opcode == 0x37:                                            # lui
            res = instr & 0xFFFFF000
        else:                                                           # HALT o ilegal
            self.fin = "halt" if instr == EBREAK else "ilegal"
            self.halt_pc = self.pc
            return False

        if res is not None and rd != 0:
            self.regs[rd] = res & MASK
        self.pc = pc_sig
        self.instrucciones += 1
        return True

    @staticmethod
    def _alu(f3, alt, a, b):
        sh = b & 0x1F
        if f3 == 0:
            return a - b if alt else a + b
        if f3 == 1:
            return a << sh
        if f3 == 2:
            return int(con_signo(a, 32) < con_signo(b, 32))
        if f3 == 3:
            return int(a < b)
        if f3 == 4:
            return a ^ b
        if f3 == 5:
            return (con_signo(a, 32) >> sh) if alt else (a >> sh)
        if f3 == 6:
            return a | b
        return a & b

    def correr(self, max_instr=10000):
        """Ejecuta hasta el HALT o hasta `max_instr` instrucciones."""
        while self.paso():
            if self.instrucciones >= max_instr:
                self.fin = "timeout"
                self.halt_pc = self.pc
                break
        return self.fin

    # ---------------- Estado final ----------------

    def palabra(self, i):
        return int.from_bytes(self.dmem[4 * i:4 * i + 4], "little")

    def estado(self):
        """Líneas del estado final (verificacion.md), sin `cycles`."""
        lineas = [f"fin {self.fin}", f"halt_pc {self.halt_pc:08x}"]
        lineas += [f"x{i:02d} {r:08x}" for i, r in enumerate(self.regs)]
        lineas.append(f"mem_k {self.k:03x}")
        lineas += [f"mem {i:03x} {self.palabra(i):08x}" for i in range(self.k)]
        return "\n".join(lineas) + "\n"


def main():
    p = argparse.ArgumentParser(description="Modelo de referencia del procesador")
    p.add_argument("hex", help="programa en .hex")
    p.add_argument("-o", "--salida", default="estado_ref.txt")
    p.add_argument("--max", type=int, default=10000, help="límite de instrucciones")
    args = p.parse_args()

    m = Modelo(leer_hex(args.hex))
    try:
        m.correr(args.max)
    except ErrorAcceso as e:
        print(f"error: {e}", file=sys.stderr)
        return 1
    with open(args.salida, "w") as f:
        f.write(m.estado())
    return 0


if __name__ == "__main__":
    sys.exit(main())
