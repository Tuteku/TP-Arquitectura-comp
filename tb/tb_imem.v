`timescale 1ns / 1ps
`default_nettype none
// Verifica imem: la escritura aparece después del flanco y la lectura es
// asíncrona, 0x400 se lee como 0x000, pc[1:0] se ignora, con i_we = 0 no se
// escribe y 200 escrituras/lecturas aleatorias contra un arreglo de referencia.

module tb_imem;
    localparam CANT = 200;

    reg         i_clk;
    reg         i_we;
    reg  [7:0]  i_waddr;
    reg  [31:0] i_wdata;
    reg  [31:0] i_raddr;
    wire [31:0] o_instr;

    reg  [31:0] ref_mem [0:255];
    integer errores;
    integer i;

    imem u_imem (
        .i_clk(i_clk),
        .i_we(i_we),
        .i_waddr(i_waddr),
        .i_wdata(i_wdata),
        .i_raddr(i_raddr),
        .o_instr(o_instr)
    );

    always #5 i_clk = ~i_clk;

    // Escribe una palabra en el próximo flanco (y en el modelo si we = 1)
    task escribir(input we, input [7:0] addr, input [31:0] data);
        begin
            @(negedge i_clk);
            i_we    = we;
            i_waddr = addr;
            i_wdata = data;
            @(posedge i_clk);
            #1;
            i_we = 0;
            if (we) ref_mem[addr] = data;
        end
    endtask

    // Lee sin esperar al reloj y compara
    task leer(input [31:0] addr, input [31:0] esperado);
        begin
            i_raddr = addr;
            #1;
            if (o_instr !== esperado) begin
                $display("  ERROR raddr %h: leido %h, esperado %h", addr, o_instr, esperado);
                errores = errores + 1;
            end
        end
    endtask

    initial begin
        errores = 0;
        i_clk   = 0;
        i_we    = 0;
        i_waddr = 0;
        i_wdata = 0;
        i_raddr = 0;

        // Llena todo con ceros (la limpieza que hace la Debug Unit)
        for (i = 0; i < 256; i = i + 1)
            escribir(1, i, 32'd0);

        // El dato aparece recién después del flanco
        @(negedge i_clk);
        i_we = 1; i_waddr = 8'd3; i_wdata = 32'h00100073;
        leer(32'h00C, 32'd0);               // antes del flanco: sigue en 0
        @(posedge i_clk); #1; i_we = 0;
        ref_mem[3] = 32'h00100073;
        leer(32'h00C, 32'h00100073);         // después del flanco

        // La lectura sigue a la dirección sin esperar al reloj
        escribir(1, 8'd4, 32'hDEADBEEF);
        leer(32'h010, 32'hDEADBEEF);
        leer(32'h00C, 32'h00100073);

        // 0x400 se lee como 0x000 y pc[1:0] se ignora
        escribir(1, 8'd0, 32'hCAFEF00D);
        leer(32'h400, 32'hCAFEF00D);
        leer(32'h001, 32'hCAFEF00D);
        leer(32'h002, 32'hCAFEF00D);
        leer(32'h403, 32'hCAFEF00D);
        leer(32'hFFFFFC00, 32'hCAFEF00D);

        // Con i_we = 0 no se escribe
        escribir(0, 8'd0, 32'h12345678);
        leer(32'h000, 32'hCAFEF00D);

        // Aleatorios: escrituras (con y sin we) y lecturas
        for (i = 0; i < CANT; i = i + 1) begin
            escribir($random, $random, $random);
            i_raddr = $random;
            leer(i_raddr, ref_mem[i_raddr[9:2]]);
        end

        // Toda la memoria contra la referencia
        for (i = 0; i < 256; i = i + 1)
            leer(i * 4, ref_mem[i]);

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule

`default_nettype wire
