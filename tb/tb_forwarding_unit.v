`timescale 1ns / 1ps
`default_nettype none
// Verifica forwarding_unit: distancia 1 y 2 por A, B y los dos, doble
// dependencia (gana EX/MEM), productores distintos, x0, valid/reg_write en 0,
// y 200 casos aleatorios contra ref_fwd.

module tb_forwarding_unit;
    localparam CANT = 200;

    reg  [4:0] rs1, rs2, ex_rd, wb_rd;
    reg        ex_valid, ex_rw, wb_valid, wb_rw;
    wire [1:0] fa, fb;

    integer errores;
    integer i;

    forwarding_unit u_forwarding_unit (
        .i_idex_rs1(rs1),
        .i_idex_rs2(rs2),
        .i_exmem_valid(ex_valid),
        .i_exmem_reg_write(ex_rw),
        .i_exmem_rd(ex_rd),
        .i_memwb_valid(wb_valid),
        .i_memwb_reg_write(wb_rw),
        .i_memwb_rd(wb_rd),
        .o_forward_a(fa),
        .o_forward_b(fb)
    );

    // Modelo de referencia para un operando, escrito con if en lugar de ?:
    function [1:0] ref_fwd(input [4:0] rs);
        begin
            ref_fwd = 2'b00;
            if (wb_valid & wb_rw & (wb_rd == rs) & (|wb_rd)) ref_fwd = 2'b01;
            if (ex_valid & ex_rw & (ex_rd == rs) & (|ex_rd)) ref_fwd = 2'b10;
        end
    endfunction

    // Aplica un caso: {rs1, rs2}, productor EX/MEM y productor MEM/WB
    task check(input [4:0] a, input [4:0] b,
               input ev, input erw, input [4:0] erd,
               input wv, input wrw, input [4:0] wrd,
               input [1:0] esp_a, input [1:0] esp_b);
        begin
            rs1 = a; rs2 = b;
            ex_valid = ev; ex_rw = erw; ex_rd = erd;
            wb_valid = wv; wb_rw = wrw; wb_rd = wrd;
            #1;
            if (fa !== esp_a || fb !== esp_b) begin
                $display("  ERROR rs1 %0d rs2 %0d ex(%b%b x%0d) wb(%b%b x%0d): A %b B %b (esperado %b %b)",
                         a, b, ev, erw, erd, wv, wrw, wrd, fa, fb, esp_a, esp_b);
                errores = errores + 1;
            end
        end
    endtask

    initial begin
        errores = 0;

        // Sin dependencias
        check(1, 2,  1, 1, 3,  1, 1, 4,  2'b00, 2'b00);

        // Distancia 1 (EX/MEM): por A, por B y por los dos
        check(5, 2,  1, 1, 5,  0, 0, 0,  2'b10, 2'b00);
        check(1, 5,  1, 1, 5,  0, 0, 0,  2'b00, 2'b10);
        check(5, 5,  1, 1, 5,  0, 0, 0,  2'b10, 2'b10);

        // Distancia 2 (MEM/WB): por A, por B y por los dos
        check(6, 2,  0, 0, 0,  1, 1, 6,  2'b01, 2'b00);
        check(1, 6,  0, 0, 0,  1, 1, 6,  2'b00, 2'b01);
        check(6, 6,  0, 0, 0,  1, 1, 6,  2'b01, 2'b01);

        // Doble dependencia del mismo registro: gana EX/MEM
        check(7, 7,  1, 1, 7,  1, 1, 7,  2'b10, 2'b10);

        // Productores distintos: A desde MEM/WB y B desde EX/MEM
        check(8, 9,  1, 1, 9,  1, 1, 8,  2'b01, 2'b10);

        // Destino x0: nunca adelanta (rs = 0 tampoco)
        check(0, 0,  1, 1, 0,  1, 1, 0,  2'b00, 2'b00);
        check(0, 3,  1, 1, 0,  1, 1, 0,  2'b00, 2'b00);

        // Productor con valid = 0 o reg_write = 0
        check(4, 4,  0, 1, 4,  0, 1, 4,  2'b00, 2'b00);
        check(4, 4,  1, 0, 4,  1, 0, 4,  2'b00, 2'b00);
        check(4, 4,  0, 1, 4,  1, 1, 4,  2'b01, 2'b01);  // cae a MEM/WB

        // Aleatorios (registros chicos para que haya coincidencias)
        for (i = 0; i < CANT; i = i + 1) begin
            rs1 = {$random} % 4; rs2 = {$random} % 4;
            ex_valid = $random; ex_rw = $random; ex_rd = {$random} % 4;
            wb_valid = $random; wb_rw = $random; wb_rd = {$random} % 4;
            check(rs1, rs2, ex_valid, ex_rw, ex_rd, wb_valid, wb_rw, wb_rd,
                  ref_fwd(rs1), ref_fwd(rs2));
        end

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule

`default_nettype wire
