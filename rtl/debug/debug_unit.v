`timescale 1ns / 1ps
`default_nettype none
// Debug Unit (protocolo.md): recibe comandos por uart_interface y controla el
// procesador con el clock enable (D7). FSM de dos bloques: un always registra
// el estado y los contadores, el otro calcula el siguiente valor y las salidas.
// Handshake como en el TP2: rd = 1 al leer un byte cuando rx_empty = 0 y
// wr = 1 al escribir uno cuando tx_full = 0 (los dos combinacionales).
// Por ahora: P -> 4B, cualquier otro byte -> 45 01.

module debug_unit
(
    input  wire         i_clk,
    input  wire         i_reset,
    // uart_interface
    input  wire [7:0]   i_r_data,
    output reg          o_rd,
    input  wire         i_rx_empty,
    output reg  [7:0]   o_w_data,
    output reg          o_wr,
    input  wire         i_tx_full,
    // Procesador (arquitectura.md)
    output wire         o_cpu_enable,
    output wire         o_cpu_reset,
    output wire         o_imem_we,
    output wire [7:0]   o_imem_waddr,
    output wire [31:0]  o_imem_wdata,
    output wire         o_dbg_dmem_we,
    output wire [7:0]   o_dbg_dmem_addr,
    output wire [31:0]  o_dbg_dmem_wdata,
    input  wire [31:0]  i_dbg_dmem_rdata,
    output wire [4:0]   o_dbg_reg_addr,
    input  wire [31:0]  i_dbg_reg_data,
    input  wire [31:0]  i_pc,
    input  wire [96:0]  i_ifid,
    input  wire [193:0] i_idex,
    input  wire [111:0] i_exmem,
    input  wire [106:0] i_memwb,
    input  wire         i_halt,
    input  wire         i_halt_illegal,
    input  wire         i_dmem_write,
    input  wire [7:0]   i_dmem_waddr
);

    // Comandos y respuestas
    localparam CMD_PING    = 8'h50;   // P
    localparam RESP_OK     = 8'h4B;   // K
    localparam RESP_ERR    = 8'h45;   // E
    localparam ERR_COMANDO = 8'h01;

    // Estados
    localparam IDLE     = 2'd0;
    localparam SEND_ACK = 2'd1;
    localparam SEND_ERR = 2'd2;

    reg [1:0] state, state_next;
    reg [7:0] err_code, err_code_next;  // código del error a mandar
    reg       idx, idx_next;            // byte de la respuesta (0 o 1)

    always @(posedge i_clk) begin
        if (i_reset) begin
            state    <= IDLE;
            err_code <= 8'd0;
            idx      <= 1'b0;
        end
        else begin
            state    <= state_next;
            err_code <= err_code_next;
            idx      <= idx_next;
        end
    end

    always @(*) begin
        state_next    = state;
        err_code_next = err_code;
        idx_next      = idx;
        o_rd          = 1'b0;
        o_wr          = 1'b0;
        o_w_data      = 8'd0;

        case (state)
            IDLE: begin
                if (!i_rx_empty) begin
                    o_rd = 1'b1;
                    if (i_r_data == CMD_PING)
                        state_next = SEND_ACK;
                    else begin
                        err_code_next = ERR_COMANDO;
                        idx_next      = 1'b0;
                        state_next    = SEND_ERR;
                    end
                end
            end

            SEND_ACK: begin
                o_w_data = RESP_OK;
                if (!i_tx_full) begin
                    o_wr       = 1'b1;
                    state_next = IDLE;
                end
            end

            SEND_ERR: begin
                o_w_data = idx ? err_code : RESP_ERR;
                if (!i_tx_full) begin
                    o_wr     = 1'b1;
                    idx_next = 1'b1;
                    if (idx)
                        state_next = IDLE;
                end
            end

            default: state_next = IDLE;
        endcase
    end

    // Procesador detenido: en IDLE cpu_enable = 0. El resto se usa desde M5-2.
    assign o_cpu_enable     = 1'b0;
    assign o_cpu_reset      = 1'b0;
    assign o_imem_we        = 1'b0;
    assign o_imem_waddr     = 8'd0;
    assign o_imem_wdata     = 32'd0;
    assign o_dbg_dmem_we    = 1'b0;
    assign o_dbg_dmem_addr  = 8'd0;
    assign o_dbg_dmem_wdata = 32'd0;
    assign o_dbg_reg_addr   = 5'd0;

endmodule

`default_nettype wire
