`timescale 1ns / 1ps
`default_nettype none // Desactiva la creacion automatica de wire, usar un nombre no declarado es un error de compilacion
// Unidad de detección de riesgos de ID (D6): pide un stall de un ciclo cuando
// un load en EX produce un registro que usa la instrucción en ID. Solo cuenta
// los registros que la instrucción realmente lee (use_rs1/use_rs2 del decoder),
// así un addi no frena por sus bits [24:20]. No frena si alguna de las dos es
// una burbuja ni si el load escribe x0.

module hazard_unit #(
    parameter NB_REG = 5
)
(
    input  wire                 i_ifid_valid,
    input  wire                 i_idex_valid,
    input  wire                 i_idex_mem_read,    // la instrucción en EX es un load
    input  wire [NB_REG-1:0]    i_idex_rd,
    input  wire [NB_REG-1:0]    i_id_rs1,
    input  wire [NB_REG-1:0]    i_id_rs2,
    input  wire                 i_id_use_rs1,
    input  wire                 i_id_use_rs2,
    output wire                 o_stall
);

    wire usa_rd = (i_id_use_rs1 && (i_idex_rd == i_id_rs1)) ||
                  (i_id_use_rs2 && (i_idex_rd == i_id_rs2));

    assign o_stall = i_ifid_valid && i_idex_valid && i_idex_mem_read &&
                     (i_idex_rd != {NB_REG{1'b0}}) && usa_rd;

endmodule
