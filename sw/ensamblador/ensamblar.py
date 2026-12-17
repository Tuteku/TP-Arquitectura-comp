"""Ensamblador del subconjunto RV32I del procesador (arquitectura.md, datapath.md).

Traduce un .asm a programa.hex (una palabra por línea, reglas del .hex de
arquitectura.md) y programa.lst (dirección, palabra y línea original):

    python3 sw/ensamblador/ensamblar.py programa.asm [-o salida]

Sin -o, los archivos quedan al lado del .asm con el mismo nombre. También se
puede usar como biblioteca:

    palabras = [p for _, p, _ in ensamblar(texto)]

Sintaxis:
    - Las 32 instrucciones de la consigna, halt/ebreak y las pseudoinstrucciones
      nop (addi x0, x0, 0) y j etiqueta (jal x0, etiqueta).
    - Registros x0 a x31. Comentarios con #. Etiquetas con "etiqueta:", solas
      en una línea o antes de una instrucción.
    - Loads, stores y jalr con la forma imm(rs1); el imm se puede omitir.
    - Inmediatos en decimal, hexadecimal (0x) o binario (0b), con signo.
    - beq, bne, jal y j saltan a una etiqueta; el desplazamiento se calcula
      desde la dirección de la instrucción y siempre es múltiplo de 4 (D3).

No agrega un HALT al final: un programa sin HALT termina como dice D10.
"""

import argparse
import os
import re
import sys

PALABRAS = 256          # IMEM de 1 KiB (D1)
EBREAK = 0x00100073     # HALT (D9)

# Opcodes (rtl/core/riscv_defs.vh)
OP_RTYPE = 0b0110011
OP_IMM = 0b0010011
OP_LOAD = 0b0000011
OP_STORE = 0b0100011
OP_BRANCH = 0b1100011
OP_JAL = 0b1101111
OP_JALR = 0b1100111
OP_LUI = 0b0110111

# Tipo R: funct3 y funct7
TIPO_R = {
    "add":  (0b000, 0b0000000),
    "sub":  (0b000, 0b0100000),
    "sll":  (0b001, 0b0000000),
    "slt":  (0b010, 0b0000000),
    "sltu": (0b011, 0b0000000),
    "xor":  (0b100, 0b0000000),
    "srl":  (0b101, 0b0000000),
    "sra":  (0b101, 0b0100000),
    "or":   (0b110, 0b0000000),
    "and":  (0b111, 0b0000000),
}

# Tipo I aritméticas con inmediato de 12 bits: funct3
TIPO_I = {
    "addi":  0b000,
    "slti":  0b010,
    "sltiu": 0b011,
    "xori":  0b100,
    "ori":   0b110,
    "andi":  0b111,
}

# Desplazamientos con shamt de 5 bits: funct3 y funct7 (bits [31:25])
SHIFTS = {
    "slli": (0b001, 0b0000000),
    "srli": (0b101, 0b0000000),
    "srai": (0b101, 0b0100000),
}

LOADS = {"lb": 0b000, "lh": 0b001, "lw": 0b010, "lbu": 0b100, "lhu": 0b101}
STORES = {"sb": 0b000, "sh": 0b001, "sw": 0b010}
BRANCHES = {"beq": 0b000, "bne": 0b001}

RE_ETIQUETA = re.compile(r"^([A-Za-z_.][A-Za-z0-9_.]*)\s*:(.*)$")
RE_NOMBRE = re.compile(r"^[A-Za-z_.][A-Za-z0-9_.]*$")
RE_REGISTRO = re.compile(r"^x([0-9]|[12][0-9]|3[01])$")
RE_INMEDIATO = re.compile(r"^[+-]?(0x[0-9a-f]+|0b[01]+|[0-9]+)$")
RE_MEMORIA = re.compile(r"^(.*)\((.*)\)$")


class ErrorEnsamblado(Exception):
    """Error en una línea del programa. `linea` cuenta desde 1 (0 si es del programa entero)."""

    def __init__(self, linea, mensaje):
        super().__init__(f"línea {linea}: {mensaje}" if linea else mensaje)
        self.linea = linea
        self.mensaje = mensaje


# ---------------- Operandos ----------------

def registro(texto, linea):
    t = texto.strip().lower()
    m = RE_REGISTRO.match(t)
    if not m:
        raise ErrorEnsamblado(linea, f"registro inválido '{texto.strip()}' (se usan x0 a x31)")
    return int(m.group(1))


def inmediato(texto, linea, minimo, maximo, que="inmediato"):
    t = texto.strip().lower().replace("_", "")
    if not RE_INMEDIATO.match(t):
        raise ErrorEnsamblado(linea, f"{que} inválido '{texto.strip()}'")
    signo = -1 if t[0] == "-" else 1
    t = t.lstrip("+-")
    base = 16 if t.startswith("0x") else 2 if t.startswith("0b") else 10   # "010" es diez, no octal
    valor = signo * int(t, base)
    if not minimo <= valor <= maximo:
        raise ErrorEnsamblado(linea, f"{que} {valor} fuera de rango ({minimo} a {maximo})")
    return valor


def memoria(texto, linea):
    """Operando imm(rs1) de loads, stores y jalr. Devuelve (imm, rs1)."""
    m = RE_MEMORIA.match(texto.strip())
    if not m:
        raise ErrorEnsamblado(linea, f"se esperaba imm(rs1) y se encontró '{texto.strip()}'")
    imm = inmediato(m.group(1), linea, -2048, 2047, "desplazamiento") if m.group(1).strip() else 0
    return imm, registro(m.group(2), linea)


def desplazamiento(texto, linea, etiquetas, pc, minimo, maximo):
    """Distancia desde pc hasta una etiqueta, para beq, bne y jal."""
    nombre = texto.strip()
    if not RE_NOMBRE.match(nombre):
        raise ErrorEnsamblado(linea, f"se esperaba una etiqueta y se encontró '{nombre}'")
    if nombre not in etiquetas:
        raise ErrorEnsamblado(linea, f"etiqueta inexistente '{nombre}'")
    offset = etiquetas[nombre] - pc
    if not minimo <= offset <= maximo:
        raise ErrorEnsamblado(linea, f"salto a '{nombre}' fuera de rango ({offset} bytes, {minimo} a {maximo})")
    return offset


# ---------------- Formatos ----------------

def tipo_r(f7, rs2, rs1, f3, rd):
    return (f7 << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | OP_RTYPE


def tipo_i(imm, rs1, f3, rd, opcode):
    return ((imm & 0xFFF) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opcode


def tipo_s(imm, rs2, rs1, f3):
    imm &= 0xFFF
    return ((imm >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((imm & 0x1F) << 7) | OP_STORE


def tipo_b(imm, rs2, rs1, f3):
    imm &= 0x1FFF
    return (((imm >> 12) & 0x1) << 31) | (((imm >> 5) & 0x3F) << 25) | (rs2 << 20) | (rs1 << 15) | \
           (f3 << 12) | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 0x1) << 7) | OP_BRANCH


def tipo_u(imm20, rd, opcode):
    return ((imm20 & 0xFFFFF) << 12) | (rd << 7) | opcode


def tipo_j(imm, rd):
    imm &= 0x1FFFFF
    return (((imm >> 20) & 0x1) << 31) | (((imm >> 1) & 0x3FF) << 21) | (((imm >> 11) & 0x1) << 20) | \
           (((imm >> 12) & 0xFF) << 12) | (rd << 7) | OP_JAL


# ---------------- Ensamblado ----------------

def operandos(texto):
    """Separa los operandos por comas. Una instrucción sin operandos da []."""
    texto = texto.strip()
    return [o.strip() for o in texto.split(",")] if texto else []


def cantidad(mnemonico, ops, n, forma, linea):
    if len(ops) != n or any(o == "" for o in ops):
        raise ErrorEnsamblado(linea, f"{mnemonico} lleva {n} operandos: {mnemonico} {forma}")


def codificar(mnemonico, ops, linea, etiquetas, pc):
    """Codifica una instrucción. `pc` es su dirección, para los saltos."""
    if mnemonico in TIPO_R:
        cantidad(mnemonico, ops, 3, "rd, rs1, rs2", linea)
        f3, f7 = TIPO_R[mnemonico]
        return tipo_r(f7, registro(ops[2], linea), registro(ops[1], linea), f3, registro(ops[0], linea))

    if mnemonico in TIPO_I:
        cantidad(mnemonico, ops, 3, "rd, rs1, imm", linea)
        imm = inmediato(ops[2], linea, -2048, 2047)
        return tipo_i(imm, registro(ops[1], linea), TIPO_I[mnemonico], registro(ops[0], linea), OP_IMM)

    if mnemonico in SHIFTS:
        cantidad(mnemonico, ops, 3, "rd, rs1, shamt", linea)
        f3, f7 = SHIFTS[mnemonico]
        shamt = inmediato(ops[2], linea, 0, 31, "shamt")
        return tipo_i((f7 << 5) | shamt, registro(ops[1], linea), f3, registro(ops[0], linea), OP_IMM)

    if mnemonico in LOADS:
        cantidad(mnemonico, ops, 2, "rd, imm(rs1)", linea)
        imm, rs1 = memoria(ops[1], linea)
        return tipo_i(imm, rs1, LOADS[mnemonico], registro(ops[0], linea), OP_LOAD)

    if mnemonico in STORES:
        cantidad(mnemonico, ops, 2, "rs2, imm(rs1)", linea)
        imm, rs1 = memoria(ops[1], linea)
        return tipo_s(imm, registro(ops[0], linea), rs1, STORES[mnemonico])

    if mnemonico in BRANCHES:
        cantidad(mnemonico, ops, 3, "rs1, rs2, etiqueta", linea)
        rs1, rs2 = registro(ops[0], linea), registro(ops[1], linea)
        offset = desplazamiento(ops[2], linea, etiquetas, pc, -4096, 4094)
        return tipo_b(offset, rs2, rs1, BRANCHES[mnemonico])

    if mnemonico == "jal":
        cantidad(mnemonico, ops, 2, "rd, etiqueta", linea)
        rd = registro(ops[0], linea)
        return tipo_j(desplazamiento(ops[1], linea, etiquetas, pc, -1048576, 1048574), rd)

    if mnemonico == "j":
        cantidad(mnemonico, ops, 1, "etiqueta", linea)
        return tipo_j(desplazamiento(ops[0], linea, etiquetas, pc, -1048576, 1048574), 0)

    if mnemonico == "jalr":
        cantidad(mnemonico, ops, 2, "rd, imm(rs1)", linea)
        rd = registro(ops[0], linea)
        imm, rs1 = memoria(ops[1], linea)
        return tipo_i(imm, rs1, 0b000, rd, OP_JALR)

    if mnemonico == "lui":
        cantidad(mnemonico, ops, 2, "rd, imm", linea)
        rd = registro(ops[0], linea)
        return tipo_u(inmediato(ops[1], linea, 0, 0xFFFFF), rd, OP_LUI)

    if mnemonico in ("halt", "ebreak"):
        cantidad(mnemonico, ops, 0, "(sin operandos)", linea)
        return EBREAK

    if mnemonico == "nop":
        cantidad(mnemonico, ops, 0, "(sin operandos)", linea)
        return tipo_i(0, 0, 0b000, 0, OP_IMM)

    raise ErrorEnsamblado(linea, f"instrucción desconocida '{mnemonico}'")


def ensamblar(texto):
    """Ensambla un programa. Devuelve una lista de (dirección, palabra, línea).

    Lanza ErrorEnsamblado con el número de línea ante el primer error.
    """
    # Primera pasada: separar etiquetas e instrucciones y asignar direcciones
    etiquetas = {}
    instrucciones = []          # (número de línea, mnemónico, operandos, texto para el .lst)
    for n, original in enumerate(texto.splitlines(), start=1):
        resto = original.split("#", 1)[0].strip()
        sin_comentario = resto
        while True:
            m = RE_ETIQUETA.match(resto)
            if not m:
                break
            nombre = m.group(1)
            if nombre in etiquetas:
                raise ErrorEnsamblado(n, f"etiqueta repetida '{nombre}'")
            etiquetas[nombre] = 4 * len(instrucciones)
            resto = m.group(2).strip()
        if not resto:
            continue
        partes = resto.split(None, 1)
        mnemonico = partes[0].lower()
        ops = operandos(partes[1]) if len(partes) > 1 else []
        instrucciones.append((n, mnemonico, ops, sin_comentario))

    if not instrucciones:
        raise ErrorEnsamblado(0, "el programa no tiene instrucciones")
    if len(instrucciones) > PALABRAS:
        raise ErrorEnsamblado(instrucciones[PALABRAS][0],
                              f"el programa tiene {len(instrucciones)} palabras (máximo {PALABRAS})")

    # Segunda pasada: codificar, ya con todas las etiquetas conocidas
    salida = []
    for i, (n, mnemonico, ops, linea) in enumerate(instrucciones):
        pc = 4 * i
        salida.append((pc, codificar(mnemonico, ops, n, etiquetas, pc), linea))
    return salida


def texto_hex(programa):
    return "".join(f"{palabra:08x}\n" for _, palabra, _ in programa)


def texto_lst(programa):
    return "".join(f"{pc:08x}  {palabra:08x}  {linea}\n" for pc, palabra, linea in programa)


def main():
    p = argparse.ArgumentParser(description="Ensamblador RV32I: .asm -> .hex y .lst")
    p.add_argument("asm", help="programa en ensamblador")
    p.add_argument("-o", "--salida",
                   help="ruta de salida sin extensión (por defecto, la del .asm)")
    args = p.parse_args()

    with open(args.asm, encoding="utf-8") as f:
        texto = f.read()
    try:
        programa = ensamblar(texto)
    except ErrorEnsamblado as e:
        print(f"{args.asm}: {e}", file=sys.stderr)
        return 1

    base = args.salida or os.path.splitext(args.asm)[0]
    with open(base + ".hex", "w", newline="\n") as f:
        f.write(texto_hex(programa))
    with open(base + ".lst", "w", newline="\n", encoding="utf-8") as f:
        f.write(texto_lst(programa))
    print(f"{args.asm}: {len(programa)} palabras -> {base}.hex, {base}.lst")
    return 0


if __name__ == "__main__":
    sys.exit(main())
