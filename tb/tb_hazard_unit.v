`timescale 1ns / 1ps
`default_nettype none // Nombre de variable no declarado hace que el compilador lo tome como error y no defina un wire.
// Verifica hazard_unit con los casos de D6: lw seguido de uso por rs1, por rs2
// y por los dos; lw -> sw del mismo dato, lw -> base de otro acceso y
// lw -> beq; lw x0; addi con los bits [24:20] iguales a idex_rd; burbujas en
// ID y en EX; productor que no es load; y todas las combinaciones de las
// entradas contra un modelo escrito caso por caso.

module tb_hazard_unit;
    localparam NB_REG = 5;

    reg                 i_ifid_valid;
    reg                 i_idex_valid;
    reg                 i_idex_mem_read;
    reg  [NB_REG-1:0]   i_idex_rd;
    reg  [NB_REG-1:0]   i_id_rs1;
    reg  [NB_REG-1:0]   i_id_rs2;
    reg                 i_id_use_rs1;
    reg                 i_id_use_rs2;
    wire                o_stall;

    integer errores;
    integer i;

    hazard_unit #(
        .NB_REG(NB_REG)
    ) u_hazard_unit (
        .i_ifid_valid(i_ifid_valid),
        .i_idex_valid(i_idex_valid),
        .i_idex_mem_read(i_idex_mem_read),
        .i_idex_rd(i_idex_rd),
        .i_id_rs1(i_id_rs1),
        .i_id_rs2(i_id_rs2),
        .i_id_use_rs1(i_id_use_rs1),
        .i_id_use_rs2(i_id_use_rs2),
        .o_stall(o_stall)
    );

    // Modelo: descarta primero los casos sin stall y después busca el uso
    function modelo(input ifid_valid, input idex_valid, input mem_read,
                    input [NB_REG-1:0] rd, input [NB_REG-1:0] rs1, input [NB_REG-1:0] rs2,
                    input use_rs1, input use_rs2);
        begin
            if (!ifid_valid || !idex_valid)     // burbuja en ID o en EX
                modelo = 1'b0;
            else if (!mem_read)                 // el productor no es un load
                modelo = 1'b0;
            else if (rd == 0)                   // lw x0: el dato se descarta
                modelo = 1'b0;
            else if (use_rs1 && rs1 == rd)
                modelo = 1'b1;
            else if (use_rs2 && rs2 == rd)
                modelo = 1'b1;
            else
                modelo = 1'b0;
        end
    endfunction

    task check(input [8*32-1:0] nombre,
               input ifid_valid, input idex_valid, input mem_read,
               input [NB_REG-1:0] rd, input [NB_REG-1:0] rs1, input [NB_REG-1:0] rs2,
               input use_rs1, input use_rs2, input esperado);
        begin
            i_ifid_valid    = ifid_valid;
            i_idex_valid    = idex_valid;
            i_idex_mem_read = mem_read;
            i_idex_rd       = rd;
            i_id_rs1        = rs1;
            i_id_rs2        = rs2;
            i_id_use_rs1    = use_rs1;
            i_id_use_rs2    = use_rs2;
            #1;
            if (o_stall !== esperado) begin // Un valor indefinido cuenta como distinto
                $display("  ERROR %0s: stall %b, esperado %b", nombre, o_stall, esperado);
                errores = errores + 1;
            end
        end
    endtask

    initial begin
        errores = 0;

        //     nombre                         ifid idex load rd     rs1    rs2    u1 u2 stall
        // lw x1,0(x2) seguido de un uso de x1
        check("lw -> uso por rs1",           1,   1,   1,   5'd1,  5'd1,  5'd4,  1, 1, 1);  // add x3,x1,x4
        check("lw -> uso por rs2",           1,   1,   1,   5'd1,  5'd4,  5'd1,  1, 1, 1);  // add x3,x4,x1
        check("lw -> uso por los dos",       1,   1,   1,   5'd1,  5'd1,  5'd1,  1, 1, 1);  // add x3,x1,x1
        check("lw -> sin uso",               1,   1,   1,   5'd1,  5'd2,  5'd3,  1, 1, 0);  // add x3,x2,x3

        // Casos de D6 que también frenan
        check("lw -> sw del mismo dato",     1,   1,   1,   5'd1,  5'd2,  5'd1,  1, 1, 1);  // sw x1,0(x2)
        check("lw -> base de otro acceso",   1,   1,   1,   5'd2,  5'd2,  5'd0,  1, 0, 1);  // lw x1,0(x2)
        check("lw -> beq",                   1,   1,   1,   5'd1,  5'd1,  5'd2,  1, 1, 1);  // beq x1,x2,..
        check("lw -> jalr",                  1,   1,   1,   5'd1,  5'd1,  5'd0,  1, 0, 1);  // jalr x0,0(x1)
        check("lw x31 -> uso",               1,   1,   1,   5'd31, 5'd31, 5'd0,  1, 0, 1);

        // lw x0: sin stall aunque la instrucción en ID lea x0
        check("lw x0 -> add x1,x0,x0",       1,   1,   1,   5'd0,  5'd0,  5'd0,  1, 1, 0);

        // addi x3,x2,imm con los bits [24:20] iguales a idex_rd: no usa rs2
        check("lw -> addi con bits = rd",    1,   1,   1,   5'd5,  5'd2,  5'd5,  1, 0, 0);
        // lui/jal no leen registros: sin stall aunque los campos coincidan
        check("lw -> lui",                   1,   1,   1,   5'd5,  5'd5,  5'd5,  0, 0, 0);

        // Burbujas en ID o en EX: sin stall
        check("burbuja en ID",               0,   1,   1,   5'd1,  5'd1,  5'd1,  1, 1, 0);
        check("burbuja en EX",               1,   0,   1,   5'd1,  5'd1,  5'd1,  1, 1, 0);
        check("burbujas en ID y EX",         0,   0,   1,   5'd1,  5'd1,  5'd1,  1, 1, 0);

        // Productor que no es load (add, jal, lui...): el forwarding alcanza
        check("add -> uso por rs1",          1,   1,   0,   5'd1,  5'd1,  5'd4,  1, 1, 0);
        check("add -> uso por rs2",          1,   1,   0,   5'd1,  5'd4,  5'd1,  1, 1, 0);

        // Todas las combinaciones de las señales de un bit con registros que
        // coinciden o no (rd, rs1 y rs2 en {0, 1, 2})
        for (i = 0; i < 32*27; i = i + 1)
            check("combinacion",
                  i[0], i[1], i[2], (i / 32) % 3, (i / 96) % 3, (i / 288) % 3, i[3], i[4],
                  modelo(i[0], i[1], i[2], (i / 32) % 3, (i / 96) % 3, (i / 288) % 3, i[3], i[4]));

        // Casos aleatorios con los 32 registros
        for (i = 0; i < 500; i = i + 1) begin
            i_idex_rd = $random;
            i_id_rs1  = ($unsigned($random) % 3 == 0) ? i_idex_rd : $random;
            i_id_rs2  = ($unsigned($random) % 3 == 0) ? i_idex_rd : $random;
            i_ifid_valid    = $random;
            i_idex_valid    = $random;
            i_idex_mem_read = $random;
            i_id_use_rs1    = $random;
            i_id_use_rs2    = $random;
            check("aleatorio",
                  i_ifid_valid, i_idex_valid, i_idex_mem_read, i_idex_rd, i_id_rs1, i_id_rs2,
                  i_id_use_rs1, i_id_use_rs2,
                  modelo(i_ifid_valid, i_idex_valid, i_idex_mem_read, i_idex_rd, i_id_rs1, i_id_rs2,
                         i_id_use_rs1, i_id_use_rs2));
        end

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule
