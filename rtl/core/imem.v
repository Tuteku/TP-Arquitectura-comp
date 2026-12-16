`timescale 1ns / 1ps
`default_nettype none
// Memoria de instrucciones de 256 palabras como RAM distribuida (D1, D2).
// Escritura síncrona desde la Debug Unit (índice de palabra) y lectura
// asíncrona desde IF. Sin reset ni enable: la limpia la Debug Unit (D7, D8).
// De la dirección de IF solo se usa raddr[9:2] (D3): 0x400 lee lo mismo que
// 0x000 y los bits [1:0] se ignoran.

module imem #(
    parameter NB_DATA = 32,
    parameter NB_ADDR = 8
)
(
    input  wire                 i_clk,
    // Escritura desde la Debug Unit
    input  wire                 i_we,
    input  wire [NB_ADDR-1:0]   i_waddr,
    input  wire [NB_DATA-1:0]   i_wdata,
    // Lectura desde IF (dirección de byte, el PC)
    input  wire [31:0]          i_raddr,
    output wire [NB_DATA-1:0]   o_instr
);

    (* ram_style = "distributed" *)
    reg [NB_DATA-1:0] mem [0:2**NB_ADDR-1];

    always @(posedge i_clk)
        if (i_we)
            mem[i_waddr] <= i_wdata;

    assign o_instr = mem[i_raddr[NB_ADDR+1:2]];

endmodule

`default_nettype wire
