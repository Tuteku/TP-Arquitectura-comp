`timescale 1ns / 1ps
`default_nettype none
// Test bench mínimo de M2-1: después del reset (i_reset o i_cpu_reset) los
// cuatro valid y o_halt están en 0, y los vectores tienen el ancho de
// latches.md (97, 194, 112 y 107 bits).

module tb_cpu_latches;

    reg          i_clk;
    reg          i_reset;
    reg          i_cpu_reset;
    reg          i_enable;
    wire [31:0]  o_dbg_dmem_rdata;
    wire [31:0]  o_dbg_reg_data;
    wire [31:0]  o_pc;
    wire [96:0]  o_ifid;
    wire [193:0] o_idex;
    wire [111:0] o_exmem;
    wire [106:0] o_memwb;
    wire         o_halt;
    wire         o_halt_illegal;
    wire         o_dmem_write;
    wire [7:0]   o_dmem_waddr;

    integer errores;

    cpu u_cpu (
        .i_clk(i_clk),
        .i_reset(i_reset),
        .i_enable(i_enable),
        .i_cpu_reset(i_cpu_reset),
        .i_imem_we(1'b0),
        .i_imem_waddr(8'd0),
        .i_imem_wdata(32'd0),
        .i_dbg_dmem_we(1'b0),
        .i_dbg_dmem_addr(8'd0),
        .i_dbg_dmem_wdata(32'd0),
        .o_dbg_dmem_rdata(o_dbg_dmem_rdata),
        .i_dbg_reg_addr(5'd0),
        .o_dbg_reg_data(o_dbg_reg_data),
        .o_pc(o_pc),
        .o_ifid(o_ifid),
        .o_idex(o_idex),
        .o_exmem(o_exmem),
        .o_memwb(o_memwb),
        .o_halt(o_halt),
        .o_halt_illegal(o_halt_illegal),
        .o_dmem_write(o_dmem_write),
        .o_dmem_waddr(o_dmem_waddr)
    );

    always #5 i_clk = ~i_clk;

    // Ancho real de cada vector: con el vector en 0, {~v} es su ancho en unos
    // (la concatenación no extiende antes de negar) y el resto queda en 0.
    wire [255:0] unos_ifid  = {~u_cpu.o_ifid};
    wire [255:0] unos_idex  = {~u_cpu.o_idex};
    wire [255:0] unos_exmem = {~u_cpu.o_exmem};
    wire [255:0] unos_memwb = {~u_cpu.o_memwb};

    function integer contar_unos(input [255:0] v);
        integer k;
        begin
            contar_unos = 0;
            for (k = 0; k < 256; k = k + 1)
                contar_unos = contar_unos + v[k];
        end
    endfunction

    task check(input [255:0] nombre, input integer obtenido, input integer esperado);
        begin
            if (obtenido !== esperado) begin
                $display("  ERROR %0s: %0d (esperado %0d)", nombre, obtenido, esperado);
                errores = errores + 1;
            end
        end
    endtask

    // Verifica el estado de reset
    task check_reset;
        begin
            check("ifid_valid",  o_ifid[0],  0);
            check("idex_valid",  o_idex[0],  0);
            check("exmem_valid", o_exmem[0], 0);
            check("memwb_valid", o_memwb[0], 0);
            check("o_halt",      o_halt,     0);
            check("o_ifid  != 0", |o_ifid,   0);
            check("o_idex  != 0", |o_idex,   0);
            check("o_exmem != 0", |o_exmem,  0);
            check("o_memwb != 0", |o_memwb,  0);
        end
    endtask

    initial begin
        errores     = 0;
        i_clk       = 0;
        i_enable    = 0;
        i_cpu_reset = 0;

        // Reset general
        i_reset = 1;
        @(posedge i_clk); #1;
        i_reset = 0;
        check_reset;

        // Anchos de latches.md
        check("ancho o_ifid",  contar_unos(unos_ifid),  97);
        check("ancho o_idex",  contar_unos(unos_idex),  194);
        check("ancho o_exmem", contar_unos(unos_exmem), 112);
        check("ancho o_memwb", contar_unos(unos_memwb), 107);

        // Reset desde la Debug Unit, con el enable en 1 (el reset tiene prioridad)
        i_enable    = 1;
        i_cpu_reset = 1;
        @(posedge i_clk); #1;
        i_cpu_reset = 0;
        check_reset;

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule

`default_nettype wire
