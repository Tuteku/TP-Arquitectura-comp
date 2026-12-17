`timescale 1ns / 1ps
`default_nettype none // Desactiva la creacion automatica de wire, usar un nombre no declarado es un error de compilacion
// Memoria de datos (D1, D2, D3): 256 palabras (1 KiB) en 4 bancos de 256 x 8,
// uno por byte de la palabra, como RAM distribuida inferida. Escritura síncrona
// por byte con máscara y lectura asíncrona. Little-endian: el banco 0 guarda
// los bits [7:0], o sea el byte de la dirección 4i.
// Un solo puerto de escritura, con un multiplexor entre MEM (solo con
// i_enable = 1) y la Debug Unit (limpieza, con el procesador detenido, D7 y D8).
// Dos puertos de lectura: MEM y la Debug Unit (volcado).
// No tiene reset: es RAM y la limpia la Debug Unit escribiendo ceros (D8).

module dmem #(
    parameter NB_ADDR = 8                       // índice de palabra: 2**NB_ADDR palabras
)
(
    input  wire                 i_clk,
    input  wire                 i_enable,
    // Escritura y lectura desde MEM (dirección de byte; se usa i_addr[NB_ADDR+1:2])
    input  wire                 i_we,
    input  wire [31:0]          i_addr,
    input  wire [3:0]           i_wmask,
    input  wire [31:0]          i_wdata,
    output wire [31:0]          o_rdata,
    // Debug Unit (i_dbg_addr es índice de palabra)
    input  wire                 i_dbg_we,       // solo con i_enable = 0
    input  wire [NB_ADDR-1:0]   i_dbg_addr,
    input  wire [31:0]          i_dbg_wdata,
    output wire [31:0]          o_dbg_rdata
);

    localparam NB_BYTE = 8;
    localparam N_BANKS = 4;
    localparam N_WORDS = 2**NB_ADDR;

    // Los bits por encima de NB_ADDR+1 se ignoran: 0x400 es lo mismo que 0x000
    wire [NB_ADDR-1:0] mem_addr = i_addr[NB_ADDR+1:2];

    // Multiplexor del puerto de escritura. Nunca compiten: la Debug Unit solo
    // escribe con i_enable = 0, y en ese caso MEM no escribe.
    wire               mem_we = i_enable && i_we;
    wire               we     = i_dbg_we || mem_we;
    wire [NB_ADDR-1:0] waddr  = i_dbg_we ? i_dbg_addr  : mem_addr;
    wire [3:0]         wmask  = i_dbg_we ? 4'b1111     : i_wmask;
    wire [31:0]        wdata  = i_dbg_we ? i_dbg_wdata : i_wdata;

    genvar b;
    generate
        for (b = 0; b < N_BANKS; b = b + 1) begin : g_bank
            (* ram_style = "distributed" *)
            reg [NB_BYTE-1:0] bank [0:N_WORDS-1];

            always @(posedge i_clk) begin
                if (we && wmask[b])
                    bank[waddr] <= wdata[NB_BYTE*b +: NB_BYTE];
            end

            // Lectura asíncrona, sin registro, para que se infiera como LUTRAM
            assign o_rdata[NB_BYTE*b +: NB_BYTE]     = bank[mem_addr];
            assign o_dbg_rdata[NB_BYTE*b +: NB_BYTE] = bank[i_dbg_addr];
        end
    endgenerate

endmodule
