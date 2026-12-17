`timescale 1ns / 1ps
`default_nettype none // Desactiva la creacion automatica de wire, usar un nombre no declarado es un error de compilacion
// Unidad de saltos de EX: decide si se salta y a dónde para beq, bne, jal y
// jalr (D4, docs/datapath.md, siguiente PC). Compara con un comparador de
// igualdad propio sobre los operandos ya adelantados (la ALU no tiene salida
// zero) y calcula PC + imm con un sumador propio. El destino de jalr es el
// resultado de la ALU (rs1 + imm) con el bit 0 en 0.

module branch_unit #(
    parameter NB_DATA = 32
)
(
    input  wire                 i_valid,        // idex_valid: una burbuja nunca salta
    input  wire                 i_branch,
    input  wire                 i_jump,
    input  wire                 i_jalr,
    input  wire [2:0]           i_funct3,       // solo el bit 0: beq (0) o bne (1)
    input  wire [NB_DATA-1:0]   i_rs1_data,     // salidas de los multiplexores de forwarding
    input  wire [NB_DATA-1:0]   i_rs2_data,
    input  wire [NB_DATA-1:0]   i_pc,
    input  wire [NB_DATA-1:0]   i_imm,
    input  wire [NB_DATA-1:0]   i_alu_result,
    output wire                 o_take,
    output wire [NB_DATA-1:0]   o_target
);

    wire                eq        = (i_rs1_data == i_rs2_data);
    wire [NB_DATA-1:0]  pc_imm    = i_pc + i_imm;
    wire [NB_DATA-1:0]  jalr_dest = i_alu_result & ~{{(NB_DATA-1){1'b0}}, 1'b1};

    assign o_take   = i_valid && (i_jump || i_jalr || (i_branch && (eq ^ i_funct3[0])));
    assign o_target = i_jalr ? jalr_dest : pc_imm;

endmodule
