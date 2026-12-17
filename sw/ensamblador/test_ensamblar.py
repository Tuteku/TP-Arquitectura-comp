"""Tests del ensamblador: python3 -m unittest sw/ensamblador/test_ensamblar.py"""

import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
from ensamblar import (ErrorEnsamblado, desplazamiento, ensamblar, texto_hex,  # noqa: E402
                       texto_lst, tipo_b, tipo_j)

ENSAMBLAR = os.path.join(os.path.dirname(__file__), "ensamblar.py")


def palabras(texto):
    return [p for _, p, _ in ensamblar(texto)]


def una(linea):
    """Ensambla una sola instrucción."""
    return palabras(linea)[0]


class TestCodificacion(unittest.TestCase):
    # Una instrucción de cada una de las 32, con valores verificados aparte
    # (codificador con cadenas de bits y ejemplos conocidos: addi x1, x0, 5 =
    # 00500093, add x3, x1, x2 = 002081b3, jalr x0, 0(x1) = 00008067)
    CASOS = [
        # Tipo R
        ("add x3, x1, x2",   0x002081B3),
        ("sub x3, x1, x2",   0x402081B3),
        ("sll x3, x1, x2",   0x002091B3),
        ("slt x3, x1, x2",   0x0020A1B3),
        ("sltu x3, x1, x2",  0x0020B1B3),
        ("xor x3, x1, x2",   0x0020C1B3),
        ("srl x3, x1, x2",   0x0020D1B3),
        ("sra x3, x1, x2",   0x4020D1B3),
        ("or x3, x1, x2",    0x0020E1B3),
        ("and x3, x1, x2",   0x0020F1B3),
        # Tipo I
        ("addi x1, x0, 5",   0x00500093),
        ("slti x1, x2, -1",  0xFFF12093),
        ("sltiu x1, x2, 1",  0x00113093),
        ("xori x1, x2, -1",  0xFFF14093),
        ("ori x1, x2, 0x7ff", 0x7FF16093),
        ("andi x1, x2, 255", 0x0FF17093),
        ("slli x1, x2, 31",  0x01F11093),
        ("srli x1, x2, 1",   0x00115093),
        ("srai x1, x2, 1",   0x40115093),
        # Loads
        ("lb x1, 4(x2)",     0x00410083),
        ("lh x1, 4(x2)",     0x00411083),
        ("lw x1, 4(x2)",     0x00412083),
        ("lbu x1, 4(x2)",    0x00414083),
        ("lhu x1, 4(x2)",    0x00415083),
        # Stores
        ("sb x1, 8(x2)",     0x00110423),
        ("sh x1, 8(x2)",     0x00111423),
        ("sw x1, 8(x2)",     0x00112423),
        # lui, jalr
        ("lui x1, 0x12345",  0x123450B7),
        ("jalr x1, 4(x5)",   0x004280E7),
    ]

    def test_instrucciones(self):
        for linea, esperado in self.CASOS:
            with self.subTest(linea=linea):
                self.assertEqual(una(linea), esperado, f"{una(linea):08x} != {esperado:08x}")

    def test_saltos(self):
        # beq, bne y jal completan las 32 (los desplazamientos salen de etiquetas)
        p = palabras("""
            inicio:
                beq x1, x2, destino     # +8
                nop
            destino:
                bne x1, x0, inicio      # -8
                jal x1, inicio          # -12
        """)
        self.assertEqual(p[0], 0x00208463)
        self.assertEqual(p[2], 0xFE009CE3)
        self.assertEqual(p[3], tipo_j(-12, 1))

    def test_ejemplos_de_la_guia(self):
        # 0xFE009CE3: bne x1, x0, -8 (bucle hacia atrás)
        p = palabras("""
            loop:
                addi x1, x1, -1
                nop
                bne x1, x0, loop
        """)
        self.assertEqual(p[2], 0xFE009CE3)
        # 0x010000EF: jal x1, +16 (llamada hacia adelante)
        p = palabras("""
                jal x1, funcion
                nop
                nop
                nop
            funcion:
                halt
        """)
        self.assertEqual(p[0], 0x010000EF)

    def test_halt_y_pseudoinstrucciones(self):
        self.assertEqual(una("halt"), 0x00100073)
        self.assertEqual(una("ebreak"), 0x00100073)
        self.assertEqual(una("nop"), 0x00000013)            # addi x0, x0, 0
        self.assertEqual(palabras("aca: j aca"), [0x0000006F])   # jal x0, 0
        self.assertEqual(palabras("j fin\nnop\nfin: halt")[0], 0x0080006F)

    def test_memoria_y_jalr(self):
        self.assertEqual(una("lw x1, -4(x2)"), 0xFFC12083)
        self.assertEqual(una("sw x1, -4(x2)"), 0xFE112E23)
        self.assertEqual(una("lw x1, (x2)"), 0x00012083)    # imm omitido = 0
        self.assertEqual(una("lw x1, 0( x2 )"), 0x00012083)
        self.assertEqual(una("jalr x0, 0(x1)"), 0x00008067)  # ret
        self.assertEqual(una("sw x31, 2047(x31)"), 0x7FFFAFA3)
        self.assertEqual(una("lw x31, -2048(x31)"), 0x800FAF83)

    def test_inmediatos(self):
        self.assertEqual(una("addi x1, x0, 2047"), 0x7FF00093)
        self.assertEqual(una("addi x1, x0, -2048"), 0x80000093)
        self.assertEqual(una("addi x1, x0, 0x10"), una("addi x1, x0, 16"))
        self.assertEqual(una("addi x1, x0, -0x10"), una("addi x1, x0, -16"))
        self.assertEqual(una("addi x1, x0, 0b101"), una("addi x1, x0, 5"))
        self.assertEqual(una("addi x1, x0, 010"), una("addi x1, x0, 10"))   # decimal, no octal
        self.assertEqual(una("addi x1, x0, +3"), una("addi x1, x0, 3"))
        self.assertEqual(una("lui x1, 0xfffff"), 0xFFFFF0B7)
        self.assertEqual(una("lui x1, 0"), 0x000000B7)
        self.assertEqual(una("slli x1, x2, 0"), 0x00011093)

    def test_limites_de_saltos(self):
        # Los extremos de los rangos no se alcanzan con 256 palabras; se
        # prueban con los codificadores y con una tabla de etiquetas a mano
        self.assertEqual(tipo_b(-4096, 2, 1, 0), 0x80208063)
        self.assertEqual(tipo_b(4092, 4, 3, 1), 0x7E419EE3)
        self.assertEqual(tipo_j(-1048576, 0), 0x8000006F)
        self.assertEqual(desplazamiento("lejos", 1, {"lejos": 4096}, 4, -4096, 4094), 4092)
        self.assertEqual(desplazamiento("lejos", 1, {"lejos": 0}, 4096, -4096, 4094), -4096)


class TestSintaxis(unittest.TestCase):

    def test_comentarios_y_lineas_vacias(self):
        p = ensamblar("""
            # encabezado
            # prueba: algo

            addi x1, x0, 5      # comentario al final
               # otro comentario
            halt
        """)
        self.assertEqual([w for _, w, _ in p], [0x00500093, 0x00100073])
        self.assertEqual([pc for pc, _, _ in p], [0, 4])

    def test_etiquetas(self):
        p = palabras("""
            a:
            b: c: addi x1, x0, 1
            d:addi x2, x0, 2
                j b
                j d
                j c
        """)
        self.assertEqual(p[2], tipo_j(-8, 0))
        self.assertEqual(p[3], tipo_j(-8, 0))
        self.assertEqual(p[4], tipo_j(-16, 0))

    def test_etiqueta_al_final(self):
        # Una etiqueta después de la última instrucción apunta a la siguiente palabra
        p = palabras("beq x0, x0, fin\nnop\nfin:")
        self.assertEqual(p[0], tipo_b(8, 0, 0, 0))

    def test_mayusculas_y_espacios(self):
        self.assertEqual(una("ADDI X1,X0,5"), 0x00500093)
        self.assertEqual(una("  add   x3 ,  x1 ,x2  "), 0x002081B3)
        self.assertEqual(una("addi\tx1,\tx0,\t5"), 0x00500093)

    def test_no_agrega_halt(self):
        self.assertEqual(palabras("addi x1, x0, 5"), [0x00500093])

    def test_hex_y_lst(self):
        p = ensamblar("inicio: addi x1, x0, 5   # cinco\n\nhalt\n")
        self.assertEqual(texto_hex(p), "00500093\n00100073\n")
        self.assertEqual(texto_lst(p),
                         "00000000  00500093  inicio: addi x1, x0, 5\n"
                         "00000004  00100073  halt\n")

    def test_256_palabras(self):
        self.assertEqual(len(palabras("nop\n" * 256)), 256)


class TestErrores(unittest.TestCase):

    def error(self, texto, linea, fragmento):
        with self.assertRaises(ErrorEnsamblado) as ctx:
            ensamblar(texto)
        self.assertEqual(ctx.exception.linea, linea, str(ctx.exception))
        self.assertIn(fragmento, ctx.exception.mensaje)

    def test_instruccion_desconocida(self):
        self.error("nop\nmul x1, x2, x3", 2, "instrucción desconocida 'mul'")
        self.error("addiu x1, x0, 1", 1, "instrucción desconocida")

    def test_registro_invalido(self):
        self.error("add x32, x1, x2", 1, "registro inválido 'x32'")
        self.error("add x1, a0, x2", 1, "registro inválido 'a0'")
        self.error("lw x1, 0(sp)", 1, "registro inválido 'sp'")
        self.error("addi x01, x0, 1", 1, "registro inválido")

    def test_inmediato_fuera_de_rango(self):
        self.error("addi x1, x0, 2048", 1, "fuera de rango")
        self.error("addi x1, x0, -2049", 1, "fuera de rango")
        self.error("andi x1, x0, 0xfff", 1, "fuera de rango")
        self.error("lw x1, 2048(x2)", 1, "fuera de rango")
        self.error("sw x1, -2049(x2)", 1, "fuera de rango")
        self.error("jalr x0, 4096(x1)", 1, "fuera de rango")

    def test_shamt_fuera_de_rango(self):
        self.error("slli x1, x2, 32", 1, "shamt 32 fuera de rango")
        self.error("srai x1, x2, -1", 1, "shamt -1 fuera de rango")

    def test_lui_fuera_de_rango(self):
        self.error("lui x1, 0x100000", 1, "fuera de rango")
        self.error("lui x1, -1", 1, "fuera de rango")

    def test_salto_fuera_de_rango(self):
        with self.assertRaises(ErrorEnsamblado) as ctx:
            desplazamiento("lejos", 7, {"lejos": 4096}, 0, -4096, 4094)        # branch
        self.assertEqual(ctx.exception.linea, 7)
        self.assertIn("fuera de rango", ctx.exception.mensaje)
        with self.assertRaises(ErrorEnsamblado):
            desplazamiento("lejos", 7, {"lejos": 0}, 4100, -4096, 4094)
        with self.assertRaises(ErrorEnsamblado):
            desplazamiento("lejos", 7, {"lejos": 1 << 20}, 0, -1048576, 1048574)  # jal

    def test_inmediato_mal_escrito(self):
        self.error("addi x1, x0, cinco", 1, "inmediato inválido")
        self.error("addi x1, x0, 0xzz", 1, "inmediato inválido")
        self.error("lw x1, 4[x2]", 1, "se esperaba imm(rs1)")

    def test_etiqueta_repetida(self):
        self.error("a: nop\nnop\na: halt", 3, "etiqueta repetida 'a'")

    def test_etiqueta_inexistente(self):
        self.error("nop\nbeq x1, x2, nada", 2, "etiqueta inexistente 'nada'")
        self.error("jal x1, nada", 1, "etiqueta inexistente")
        self.error("j nada", 1, "etiqueta inexistente")

    def test_salto_a_numero(self):
        self.error("beq x1, x2, 8", 1, "se esperaba una etiqueta")

    def test_cantidad_de_operandos(self):
        self.error("add x1, x2", 1, "add lleva 3 operandos")
        self.error("addi x1, x2, 3, 4", 1, "lleva 3 operandos")
        self.error("halt x1", 1, "lleva 0 operandos")
        self.error("add x1, , x2", 1, "lleva 3 operandos")

    def test_programa_demasiado_largo(self):
        self.error("nop\n" * 257, 257, "257 palabras (máximo 256)")

    def test_programa_vacio(self):
        self.error("# solo comentarios\n\n", 0, "no tiene instrucciones")


class TestLineaDeComandos(unittest.TestCase):

    def correr(self, *args):
        return subprocess.run([sys.executable, ENSAMBLAR, *args], capture_output=True, text=True)

    def test_genera_hex_y_lst(self):
        with tempfile.TemporaryDirectory() as d:
            asm = os.path.join(d, "prueba.asm")
            with open(asm, "w") as f:
                f.write("addi x1, x0, 5\nhalt\n")
            r = self.correr(asm)
            self.assertEqual(r.returncode, 0, r.stderr)
            with open(os.path.join(d, "prueba.hex")) as f:
                self.assertEqual(f.read(), "00500093\n00100073\n")
            with open(os.path.join(d, "prueba.lst")) as f:
                self.assertEqual(f.read(), "00000000  00500093  addi x1, x0, 5\n"
                                           "00000004  00100073  halt\n")

    def test_salida_con_o(self):
        with tempfile.TemporaryDirectory() as d:
            asm = os.path.join(d, "prueba.asm")
            with open(asm, "w") as f:
                f.write("halt\n")
            r = self.correr(asm, "-o", os.path.join(d, "programa"))
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue(os.path.exists(os.path.join(d, "programa.hex")))
            self.assertTrue(os.path.exists(os.path.join(d, "programa.lst")))

    def test_error_sin_archivos(self):
        with tempfile.TemporaryDirectory() as d:
            asm = os.path.join(d, "mal.asm")
            with open(asm, "w") as f:
                f.write("nop\nadd x1, x2, x99\n")
            r = self.correr(asm)
            self.assertEqual(r.returncode, 1)
            self.assertIn("línea 2", r.stderr)
            self.assertFalse(os.path.exists(os.path.join(d, "mal.hex")))


if __name__ == "__main__":
    unittest.main()
