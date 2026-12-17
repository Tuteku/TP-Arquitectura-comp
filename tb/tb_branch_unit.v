`timescale 1ns / 1ps
`default_nettype none // Nombre de variable no declarado hace que el compilador lo tome como error y no defina un wire.
// Verifica branch_unit: beq y bne tomados y no tomados, jal con inmediato
// positivo y negativo, jalr con el bit 0 del resultado de la ALU en 1, que con
// i_valid = 0 nunca salta, y 200 casos aleatorios contra el modelo.

`include "riscv_defs.vh"

module tb_branch_unit;
    localparam NB_DATA = 32;
    localparam CANT    = 200;

    reg                 i_valid;
    reg                 i_branch;
    reg                 i_jump;
    reg                 i_jalr;
    reg  [2:0]          i_funct3;
    reg  [NB_DATA-1:0]  i_rs1_data;
    reg  [NB_DATA-1:0]  i_rs2_data;
    reg  [NB_DATA-1:0]  i_pc;
    reg  [NB_DATA-1:0]  i_imm;
    reg  [NB_DATA-1:0]  i_alu_result;
    wire                o_take;
    wire [NB_DATA-1:0]  o_target;

    integer errores;
    integer i;

    branch_unit #(
        .NB_DATA(NB_DATA)
    ) u_branch_unit (
        .i_valid(i_valid),
        .i_branch(i_branch),
        .i_jump(i_jump),
        .i_jalr(i_jalr),
        .i_funct3(i_funct3),
        .i_rs1_data(i_rs1_data),
        .i_rs2_data(i_rs2_data),
        .i_pc(i_pc),
        .i_imm(i_imm),
        .i_alu_result(i_alu_result),
        .o_take(o_take),
        .o_target(o_target)
    );

    // Modelo de referencia, escrito con la tabla de D4 instrucción por
    // instrucción en lugar de la ecuación del módulo
    reg                 ref_take;
    reg  [NB_DATA-1:0]  ref_target;

    task modelo;
        begin
            ref_take   = 1'b0;
            ref_target = i_pc + i_imm;
            if (i_valid) begin
                if (i_jalr) begin
                    ref_take   = 1'b1;
                    ref_target = {i_alu_result[NB_DATA-1:1], 1'b0};
                end
                else if (i_jump)
                    ref_take = 1'b1;
                else if (i_branch) begin
                    if (i_funct3[0] == 1'b0)                    // beq
                        ref_take = (i_rs1_data == i_rs2_data);
                    else                                        // bne
                        ref_take = (i_rs1_data != i_rs2_data);
                end
            end
            else if (i_jalr)
                ref_target = {i_alu_result[NB_DATA-1:1], 1'b0};
        end
    endtask

    // Aplica las entradas y compara. El destino solo importa si se salta.
    task check(input [8*24-1:0] nombre,
               input valid, input branch, input jump, input jalr, input [2:0] funct3,
               input [NB_DATA-1:0] rs1, input [NB_DATA-1:0] rs2,
               input [NB_DATA-1:0] pc,  input [NB_DATA-1:0] imm,
               input [NB_DATA-1:0] alu_result);
        begin
            i_valid      = valid;
            i_branch     = branch;
            i_jump       = jump;
            i_jalr       = jalr;
            i_funct3     = funct3;
            i_rs1_data   = rs1;
            i_rs2_data   = rs2;
            i_pc         = pc;
            i_imm        = imm;
            i_alu_result = alu_result;
            #1;
            modelo;
            if (o_take !== ref_take || (ref_take && o_target !== ref_target)) begin // x cuenta como distinto
                $display("  ERROR %0s: take %b target %h, esperado take %b target %h",
                         nombre, o_take, o_target, ref_take, ref_target);
                errores = errores + 1;
            end
        end
    endtask

    // Compara contra valores fijos, para no depender solo del modelo
    task check_fijo(input [8*24-1:0] nombre, input take, input [NB_DATA-1:0] target);
        begin
            if (o_take !== take || (take && o_target !== target)) begin
                $display("  ERROR %0s: take %b target %h, esperado take %b target %h",
                         nombre, o_take, o_target, take, target);
                errores = errores + 1;
            end
        end
    endtask

    initial begin
        errores = 0;

        //     nombre               val br  j   jalr funct3    rs1           rs2           pc            imm           alu_result
        // beq tomado y no tomado
        check("beq tomado",         1, 1, 0, 0, `F3_BEQ, 32'h0000_0005, 32'h0000_0005, 32'h0000_0010, 32'hFFFF_FFF8, 32'h0);
        check_fijo("beq tomado", 1'b1, 32'h0000_0008);
        check("beq no tomado",      1, 1, 0, 0, `F3_BEQ, 32'h0000_0005, 32'h0000_0006, 32'h0000_0010, 32'hFFFF_FFF8, 32'h0);
        check_fijo("beq no tomado", 1'b0, 32'h0);
        check("beq difiere bit 31", 1, 1, 0, 0, `F3_BEQ, 32'h8000_0000, 32'h0000_0000, 32'h0000_0010, 32'h0000_0008, 32'h0);
        check_fijo("beq difiere bit 31", 1'b0, 32'h0);

        // bne tomado y no tomado
        check("bne tomado",         1, 1, 0, 0, `F3_BNE, 32'h0000_0001, 32'h0000_0000, 32'h0000_0020, 32'h0000_0010, 32'h0);
        check_fijo("bne tomado", 1'b1, 32'h0000_0030);
        check("bne no tomado",      1, 1, 0, 0, `F3_BNE, 32'hDEAD_BEEF, 32'hDEAD_BEEF, 32'h0000_0020, 32'h0000_0010, 32'h0);
        check_fijo("bne no tomado", 1'b0, 32'h0);

        // jal: siempre salta a PC + imm (ejemplos de la guía: +16 y -8)
        check("jal adelante",       1, 0, 1, 0, 3'b000,  32'h0,         32'h0,         32'h0000_0004, 32'h0000_0010, 32'h0);
        check_fijo("jal adelante", 1'b1, 32'h0000_0014);
        check("jal atras",          1, 0, 1, 0, 3'b000,  32'h0,         32'h0,         32'h0000_0010, 32'hFFFF_FFF8, 32'h0);
        check_fijo("jal atras", 1'b1, 32'h0000_0008);
        check("jal funct3 = 001",   1, 0, 1, 0, 3'b001,  32'h1,         32'h1,         32'h0000_0010, 32'h0000_0004, 32'h0);
        check_fijo("jal funct3 = 001", 1'b1, 32'h0000_0014);

        // jalr: destino = resultado de la ALU con el bit 0 en 0
        check("jalr bit 0 en 1",    1, 0, 0, 1, 3'b000,  32'h0,         32'h0,         32'h0000_0040, 32'h0000_0001, 32'h0000_0105);
        check_fijo("jalr bit 0 en 1", 1'b1, 32'h0000_0104);
        check("jalr bit 0 en 0",    1, 0, 0, 1, 3'b000,  32'h0,         32'h0,         32'h0000_0040, 32'h0000_0000, 32'h0000_0100);
        check_fijo("jalr bit 0 en 0", 1'b1, 32'h0000_0100);
        check("jalr todo en 1",     1, 0, 0, 1, 3'b000,  32'h0,         32'h0,         32'h0000_0040, 32'h0000_0000, 32'hFFFF_FFFF);
        check_fijo("jalr todo en 1", 1'b1, 32'hFFFF_FFFE);

        // Instrucción que no es salto: nunca salta, aunque rs1 == rs2
        check("no salto",           1, 0, 0, 0, `F3_BEQ, 32'h0000_0007, 32'h0000_0007, 32'h0000_0010, 32'h0000_0008, 32'h0);
        check_fijo("no salto", 1'b0, 32'h0);

        // Con i_valid = 0 nunca salta, con cualquier combinación de branch/jump/jalr
        for (i = 0; i < 16; i = i + 1) begin
            check("burbuja", 0, i[0], i[1], i[2], {2'b00, i[3]},
                  32'h0000_0003, 32'h0000_0003, 32'h0000_0010, 32'h0000_0004, 32'h0000_0021);
            check_fijo("burbuja", 1'b0, 32'h0);
        end

        // Casos aleatorios contra el modelo. Las señales de control son
        // excluyentes (una sola en 1, o ninguna), como las arma el decoder.
        // En la mitad de los casos rs2 = rs1 para que beq/bne salten seguido.
        for (i = 0; i < CANT; i = i + 1) begin
            i_rs1_data = $random;
            case ($unsigned($random) % 4)
                0: check("aleatorio", $random, 1, 0, 0, $random, i_rs1_data, ($random & 1) ? i_rs1_data : $random,
                         $random, $random, $random);
                1: check("aleatorio", $random, 0, 1, 0, $random, i_rs1_data, $random, $random, $random, $random);
                2: check("aleatorio", $random, 0, 0, 1, $random, i_rs1_data, $random, $random, $random, $random);
                3: check("aleatorio", $random, 0, 0, 0, $random, i_rs1_data, i_rs1_data, $random, $random, $random);
            endcase
        end

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule
