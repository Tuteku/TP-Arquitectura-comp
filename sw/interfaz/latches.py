"""Campos de cada latch (latches.md). Es la única definición en el software:
el decodificador del volcado y cualquier tabla se arman desde acá.

Cada latch es una lista de (nombre, ancho), con el primer campo en el bit 0.
"""

IFID = [
    ("valid", 1), ("pc", 32), ("pc4", 32), ("instr", 32),
]

IDEX = [
    ("valid", 1), ("pc", 32), ("pc4", 32), ("rs1_data", 32), ("rs2_data", 32),
    ("imm", 32), ("rs1", 5), ("rs2", 5), ("rd", 5), ("funct3", 3),
    ("alu_ctrl", 4), ("alu_src", 1), ("branch", 1), ("jump", 1), ("jalr", 1),
    ("mem_read", 1), ("mem_write", 1), ("reg_write", 1), ("result_src", 2),
    ("halt", 1), ("illegal", 1),
]

EXMEM = [
    ("valid", 1), ("alu_result", 32), ("store_data", 32), ("pc4", 32), ("rd", 5),
    ("funct3", 3), ("mem_read", 1), ("mem_write", 1), ("reg_write", 1),
    ("result_src", 2), ("halt", 1), ("illegal", 1),
]

MEMWB = [
    ("valid", 1), ("alu_result", 32), ("mem_data", 32), ("pc4", 32), ("rd", 5),
    ("reg_write", 1), ("result_src", 2), ("halt", 1), ("illegal", 1),
]

# En el orden del volcado
LATCHES = [("ifid", IFID), ("idex", IDEX), ("exmem", EXMEM), ("memwb", MEMWB)]


def bits(campos):
    return sum(ancho for _, ancho in campos)


def num_bytes(campos):
    return (bits(campos) + 7) // 8


def decodificar(campos, datos):
    """Bytes de un latch (byte bajo primero) -> {campo: valor}."""
    vector = int.from_bytes(datos, "little")
    valores = {}
    for nombre, ancho in campos:
        valores[nombre] = vector & ((1 << ancho) - 1)
        vector >>= ancho
    return valores
