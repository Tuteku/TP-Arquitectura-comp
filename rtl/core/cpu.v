`timescale 1ns / 1ps
`default_nettype none
// Tope del procesador: puertos hacia la Debug Unit (arquitectura.md), los
// cuatro latches de latches.md, el reset y el enable efectivo (D7, D8).
// Las etapas se conectan en M2-2 (IF e ID) y M2-3 (EX, MEM y WB): cada una
// completa el bloque "else if (en)" de sus latches.

module cpu
(
    input  wire         i_clk,
    input  wire         i_reset,
    // Control desde la Debug Unit
    input  wire         i_enable,
    input  wire         i_cpu_reset,
    // Escritura de la IMEM
    input  wire         i_imem_we,
    input  wire [7:0]   i_imem_waddr,
    input  wire [31:0]  i_imem_wdata,
    // Limpieza y lectura de la DMEM
    input  wire         i_dbg_dmem_we,
    input  wire [7:0]   i_dbg_dmem_addr,
    input  wire [31:0]  i_dbg_dmem_wdata,
    output wire [31:0]  o_dbg_dmem_rdata,
    // Lectura del banco de registros
    input  wire [4:0]   i_dbg_reg_addr,
    output wire [31:0]  o_dbg_reg_data,
    // Estado para el volcado
    output wire [31:0]  o_pc,
    output wire [96:0]  o_ifid,
    output wire [193:0] o_idex,
    output wire [111:0] o_exmem,
    output wire [106:0] o_memwb,
    output wire         o_halt,
    output wire         o_halt_illegal,
    // Stores, para calcular la memoria usada
    output wire         o_dmem_write,
    output wire [7:0]   o_dmem_waddr
);

    // Reset síncrono con prioridad sobre el enable (D8)
    wire rst = i_reset | i_cpu_reset;

    // ---------------- Latches (latches.md) ----------------

    // IF/ID
    reg         ifid_valid;
    reg [31:0]  ifid_pc;
    reg [31:0]  ifid_pc4;
    reg [31:0]  ifid_instr;

    // ID/EX
    reg         idex_valid;
    reg [31:0]  idex_pc;
    reg [31:0]  idex_pc4;
    reg [31:0]  idex_rs1_data;
    reg [31:0]  idex_rs2_data;
    reg [31:0]  idex_imm;
    reg [4:0]   idex_rs1;
    reg [4:0]   idex_rs2;
    reg [4:0]   idex_rd;
    reg [2:0]   idex_funct3;
    reg [3:0]   idex_alu_ctrl;
    reg         idex_alu_src;
    reg         idex_branch;
    reg         idex_jump;
    reg         idex_jalr;
    reg         idex_mem_read;
    reg         idex_mem_write;
    reg         idex_reg_write;
    reg [1:0]   idex_result_src;
    reg         idex_halt;
    reg         idex_illegal;

    // EX/MEM
    reg         exmem_valid;
    reg [31:0]  exmem_alu_result;
    reg [31:0]  exmem_store_data;
    reg [31:0]  exmem_pc4;
    reg [4:0]   exmem_rd;
    reg [2:0]   exmem_funct3;
    reg         exmem_mem_read;
    reg         exmem_mem_write;
    reg         exmem_reg_write;
    reg [1:0]   exmem_result_src;
    reg         exmem_halt;
    reg         exmem_illegal;

    // MEM/WB
    reg         memwb_valid;
    reg [31:0]  memwb_alu_result;
    reg [31:0]  memwb_mem_data;
    reg [31:0]  memwb_pc4;
    reg [4:0]   memwb_rd;
    reg         memwb_reg_write;
    reg [1:0]   memwb_result_src;
    reg         memwb_halt;
    reg         memwb_illegal;

    // HALT y enable efectivo (D7): al llegar el HALT a MEM/WB todo se congela
    assign o_halt         = memwb_valid && memwb_halt;
    assign o_halt_illegal = memwb_illegal;
    wire   en             = i_enable && !o_halt;

    // IF/ID (M2-2)
    always @(posedge i_clk) begin
        if (rst) begin
            ifid_valid <= 1'b0;
            ifid_pc    <= 32'd0;
            ifid_pc4   <= 32'd0;
            ifid_instr <= 32'd0;
        end
        else if (en) begin
            // M2-2: cargar PC, PC + 4 e instrucción
        end
    end

    // ID/EX (M2-2)
    always @(posedge i_clk) begin
        if (rst) begin
            idex_valid      <= 1'b0;
            idex_pc         <= 32'd0;
            idex_pc4        <= 32'd0;
            idex_rs1_data   <= 32'd0;
            idex_rs2_data   <= 32'd0;
            idex_imm        <= 32'd0;
            idex_rs1        <= 5'd0;
            idex_rs2        <= 5'd0;
            idex_rd         <= 5'd0;
            idex_funct3     <= 3'd0;
            idex_alu_ctrl   <= 4'd0;
            idex_alu_src    <= 1'b0;
            idex_branch     <= 1'b0;
            idex_jump       <= 1'b0;
            idex_jalr       <= 1'b0;
            idex_mem_read   <= 1'b0;
            idex_mem_write  <= 1'b0;
            idex_reg_write  <= 1'b0;
            idex_result_src <= 2'd0;
            idex_halt       <= 1'b0;
            idex_illegal    <= 1'b0;
        end
        else if (en) begin
            // M2-2: cargar operandos, inmediato y señales de control
        end
    end

    // EX/MEM (M2-3)
    always @(posedge i_clk) begin
        if (rst) begin
            exmem_valid      <= 1'b0;
            exmem_alu_result <= 32'd0;
            exmem_store_data <= 32'd0;
            exmem_pc4        <= 32'd0;
            exmem_rd         <= 5'd0;
            exmem_funct3     <= 3'd0;
            exmem_mem_read   <= 1'b0;
            exmem_mem_write  <= 1'b0;
            exmem_reg_write  <= 1'b0;
            exmem_result_src <= 2'd0;
            exmem_halt       <= 1'b0;
            exmem_illegal    <= 1'b0;
        end
        else if (en) begin
            // M2-3: cargar resultado de la ALU y lo que sigue de ID/EX
        end
    end

    // MEM/WB (M2-3)
    always @(posedge i_clk) begin
        if (rst) begin
            memwb_valid      <= 1'b0;
            memwb_alu_result <= 32'd0;
            memwb_mem_data   <= 32'd0;
            memwb_pc4        <= 32'd0;
            memwb_rd         <= 5'd0;
            memwb_reg_write  <= 1'b0;
            memwb_result_src <= 2'd0;
            memwb_halt       <= 1'b0;
            memwb_illegal    <= 1'b0;
        end
        else if (en) begin
            // M2-3: cargar dato leído y lo que sigue de EX/MEM
        end
    end

    // ---------------- Vectores para el volcado ----------------
    // Primer campo de la tabla de latches.md en el bit 0

    assign o_ifid  = {ifid_instr, ifid_pc4, ifid_pc, ifid_valid};

    assign o_idex  = {idex_illegal, idex_halt, idex_result_src, idex_reg_write,
                      idex_mem_write, idex_mem_read, idex_jalr, idex_jump,
                      idex_branch, idex_alu_src, idex_alu_ctrl, idex_funct3,
                      idex_rd, idex_rs2, idex_rs1, idex_imm, idex_rs2_data,
                      idex_rs1_data, idex_pc4, idex_pc, idex_valid};

    assign o_exmem = {exmem_illegal, exmem_halt, exmem_result_src, exmem_reg_write,
                      exmem_mem_write, exmem_mem_read, exmem_funct3, exmem_rd,
                      exmem_pc4, exmem_store_data, exmem_alu_result, exmem_valid};

    assign o_memwb = {memwb_illegal, memwb_halt, memwb_result_src, memwb_reg_write,
                      memwb_rd, memwb_pc4, memwb_mem_data, memwb_alu_result,
                      memwb_valid};

    // ---------------- Pendientes de M2-2 y M2-3 ----------------
    assign o_pc             = 32'd0;    // M2-2: PC
    assign o_dbg_reg_data   = 32'd0;    // M2-2: register_file
    assign o_dbg_dmem_rdata = 32'd0;    // M2-3: dmem
    assign o_dmem_write     = 1'b0;     // M2-3: en && exmem_valid && exmem_mem_write
    assign o_dmem_waddr     = 8'd0;     // M2-3: exmem_alu_result[9:2]

endmodule

`default_nettype wire
