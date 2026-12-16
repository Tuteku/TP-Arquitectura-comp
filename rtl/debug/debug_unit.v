`timescale 1ns / 1ps
`default_nettype none
// Debug Unit (protocolo.md): recibe comandos por uart_interface y controla el
// procesador con el clock enable (D7). FSM de dos bloques: un always registra
// el estado y los contadores, el otro calcula el siguiente valor y las salidas.
// Handshake como en el TP2: rd = 1 al leer un byte cuando rx_empty = 0 y
// wr = 1 al escribir uno cuando tx_full = 0 (los dos combinacionales).
// P -> 4B, R corre hasta HALT o watchdog, S ejecuta un ciclo, otro -> 45 01.
// El volcado completo (D, M5-4) y la carga (L, M5-2) se agregan después: por
// ahora DUMP manda solo la marca y el estado.

module debug_unit #(
    parameter WATCHDOG_CYCLES = 2**20
)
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
    localparam CMD_RUN     = 8'h52;   // R
    localparam CMD_STEP    = 8'h53;   // S
    localparam RESP_OK     = 8'h4B;   // K
    localparam RESP_ERR    = 8'h45;   // E
    localparam RESP_DUMP   = 8'hA5;
    localparam ERR_COMANDO = 8'h01;
    localparam ERR_SIN_PRG = 8'h03;

    // Estados del volcado
    localparam ST_PASO     = 8'h01;
    localparam ST_HALT     = 8'h02;
    localparam ST_ILEGAL   = 8'h03;
    localparam ST_WATCHDOG = 8'h04;
    localparam ST_TERMINO  = 8'h05;

    // Estados de la FSM
    localparam IDLE     = 3'd0;
    localparam SEND_ACK = 3'd1;
    localparam SEND_ERR = 3'd2;
    localparam CHECK    = 3'd3;     // R o S: decide si se puede ejecutar
    localparam RUN      = 3'd4;
    localparam STEP     = 3'd5;     // un ciclo con cpu_enable = 1
    localparam STEP_END = 3'd6;     // mira si ese ciclo terminó el programa
    localparam DUMP     = 3'd7;

    reg [2:0]  state, state_next;
    reg [7:0]  code, code_next;         // código de error o estado del volcado
    reg        idx, idx_next;           // byte de la respuesta (0 o 1)
    reg        modo_step, modo_step_next;
    reg [31:0] watchdog, watchdog_next;
    reg [31:0] ciclos;                  // ciclos en que el procesador avanzó
    reg        cargado;                 // hay un programa cargado (lo pone L, M5-2)

    always @(posedge i_clk) begin
        if (i_reset) begin
            state     <= IDLE;
            code      <= 8'd0;
            idx       <= 1'b0;
            modo_step <= 1'b0;
            watchdog  <= 32'd0;
            cargado   <= 1'b0;
        end
        else begin
            state     <= state_next;
            code      <= code_next;
            idx       <= idx_next;
            modo_step <= modo_step_next;
            watchdog  <= watchdog_next;
        end
    end

    // Contador de ciclos (D7): suma cuando el procesador avanza
    always @(posedge i_clk) begin
        if (i_reset || o_cpu_reset)
            ciclos <= 32'd0;
        else if (o_cpu_enable && !i_halt)
            ciclos <= ciclos + 1;
    end

    // Estado del volcado cuando el programa terminó
    wire [7:0] st_fin = i_halt_illegal ? ST_ILEGAL : ST_HALT;

    always @(*) begin
        state_next     = state;
        code_next      = code;
        idx_next       = idx;
        modo_step_next = modo_step;
        watchdog_next  = watchdog;
        o_rd          = 1'b0;
        o_wr          = 1'b0;
        o_w_data      = 8'd0;

        case (state)
            IDLE: begin
                if (!i_rx_empty) begin
                    o_rd = 1'b1;
                    idx_next = 1'b0;
                    case (i_r_data)
                        CMD_PING : state_next = SEND_ACK;
                        CMD_RUN  : begin modo_step_next = 1'b0; state_next = CHECK; end
                        CMD_STEP : begin modo_step_next = 1'b1; state_next = CHECK; end
                        default  : begin code_next = ERR_COMANDO; state_next = SEND_ERR; end
                    endcase
                end
            end

            CHECK: begin
                if (!cargado) begin
                    code_next  = ERR_SIN_PRG;
                    state_next = SEND_ERR;
                end
                else if (i_halt) begin
                    code_next  = ST_TERMINO;
                    state_next = DUMP;
                end
                else begin
                    watchdog_next = 32'd0;
                    state_next    = modo_step ? STEP : RUN;
                end
            end

            // cpu_enable = !i_halt (ver abajo); no se lee la UART
            RUN: begin
                watchdog_next = watchdog + 1;
                if (i_halt) begin
                    code_next  = st_fin;
                    state_next = DUMP;
                end
                else if (watchdog == WATCHDOG_CYCLES - 1) begin
                    code_next  = ST_WATCHDOG;
                    state_next = DUMP;
                end
            end

            STEP: state_next = STEP_END;

            STEP_END: begin
                code_next  = i_halt ? st_fin : ST_PASO;
                state_next = DUMP;
            end

            // M5-4: acá va el volcado completo; por ahora marca y estado
            DUMP: begin
                o_w_data = idx ? code : RESP_DUMP;
                if (!i_tx_full) begin
                    o_wr     = 1'b1;
                    idx_next = 1'b1;
                    if (idx)
                        state_next = IDLE;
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
                o_w_data = idx ? code : RESP_ERR;
                if (!i_tx_full) begin
                    o_wr     = 1'b1;
                    idx_next = 1'b1;
                    if (idx)
                        state_next = IDLE;
                end
            end
        endcase
    end

    // Clock enable (D7): solo en RUN (hasta el HALT) y en el ciclo de STEP
    assign o_cpu_enable     = ((state == RUN) || (state == STEP)) && !i_halt;

    // El resto se usa desde M5-2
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
