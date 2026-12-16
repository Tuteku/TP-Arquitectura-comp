`timescale 1ns / 1ps
`default_nettype none
// Unidad de forwarding de EX (D6). Para cada operando elige de dónde sale:
// 10 = EX/MEM, 01 = MEM/WB, 00 = valor leído en ID. EX/MEM tiene prioridad
// porque es el valor más reciente. Nunca se adelanta x0.

module forwarding_unit
(
    input  wire [4:0]   i_idex_rs1,
    input  wire [4:0]   i_idex_rs2,
    input  wire         i_exmem_valid,
    input  wire         i_exmem_reg_write,
    input  wire [4:0]   i_exmem_rd,
    input  wire         i_memwb_valid,
    input  wire         i_memwb_reg_write,
    input  wire [4:0]   i_memwb_rd,
    output wire [1:0]   o_forward_a,
    output wire [1:0]   o_forward_b
);

    // Productores que escriben un registro distinto de x0
    wire exmem_escribe = i_exmem_valid && i_exmem_reg_write && (i_exmem_rd != 5'd0);
    wire memwb_escribe = i_memwb_valid && i_memwb_reg_write && (i_memwb_rd != 5'd0);

    assign o_forward_a = (exmem_escribe && i_exmem_rd == i_idex_rs1) ? 2'b10 :
                         (memwb_escribe && i_memwb_rd == i_idex_rs1) ? 2'b01 :
                                                                       2'b00;

    assign o_forward_b = (exmem_escribe && i_exmem_rd == i_idex_rs2) ? 2'b10 :
                         (memwb_escribe && i_memwb_rd == i_idex_rs2) ? 2'b01 :
                                                                       2'b00;

endmodule

`default_nettype wire
