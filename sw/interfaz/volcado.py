"""Decodificación del volcado de estado (protocolo.md) y conversión al formato
de estado de verificacion.md, para comparar la placa con comparar.py."""

from latches import LATCHES, decodificar, num_bytes

MARCA = 0xA5
LARGO_BASE = 207        # largo con K = 0
OFFSET_K = 204

ESTADOS = {0: "detenido", 1: "paso", 2: "halt", 3: "ilegal", 4: "watchdog", 5: "terminado"}


class ErrorVolcado(Exception):
    pass


def _palabra(datos, offset):
    return int.from_bytes(datos[offset:offset + 4], "little")


def decodificar_volcado(datos):
    """Valida la trama y la devuelve como diccionario."""
    datos = bytes(datos)
    if len(datos) < LARGO_BASE:
        raise ErrorVolcado(f"trama corta: {len(datos)} bytes")
    if datos[0] != MARCA:
        raise ErrorVolcado(f"marca {datos[0]:#04x} (esperada 0xa5)")
    k = int.from_bytes(datos[OFFSET_K:OFFSET_K + 2], "little")
    if len(datos) != LARGO_BASE + 4 * k:
        raise ErrorVolcado(f"largo {len(datos)} (esperado {LARGO_BASE + 4 * k} con K = {k})")
    checksum = 0
    for b in datos[:-1]:
        checksum ^= b
    if checksum != datos[-1]:
        raise ErrorVolcado(f"checksum {datos[-1]:#04x} (calculado {checksum:#04x})")

    v = {
        "estado": datos[1],
        "ciclos": _palabra(datos, 2),
        "pc": _palabra(datos, 6),
        "regs": [_palabra(datos, 10 + 4 * i) for i in range(32)],
        "k": k,
        "mem": [_palabra(datos, 206 + 4 * i) for i in range(k)],
    }
    offset = 138
    for nombre, campos in LATCHES:
        n = num_bytes(campos)
        v[nombre] = decodificar(campos, datos[offset:offset + n])
        offset += n
    return v


def a_estado(v):
    """Volcado decodificado -> texto en el formato de verificacion.md."""
    fin = {2: "halt", 3: "ilegal", 4: "timeout"}.get(v["estado"], ESTADOS.get(v["estado"], "?"))
    halt_pc = (v["memwb"]["pc4"] - 4) & 0xFFFFFFFF
    lineas = [f"fin {fin}", f"halt_pc {halt_pc:08x}"]
    lineas += [f"x{i:02d} {r:08x}" for i, r in enumerate(v["regs"])]
    lineas.append(f"mem_k {v['k']:03x}")
    lineas += [f"mem {i:03x} {w:08x}" for i, w in enumerate(v["mem"])]
    lineas.append(f"cycles {v['ciclos']}")
    return "\n".join(lineas) + "\n"
