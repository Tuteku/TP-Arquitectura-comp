`timescale 1ns / 1ps
`default_nettype none // Nombre de variable no declarado hace que el compilador lo tome como error y no defina un wire.
// Verifica dmem: limpieza por el puerto de la Debug Unit, lectura asíncrona
// (el dato escrito aparece después del flanco y la lectura sigue a la dirección
// sin esperar al reloj), que con i_enable = 0 MEM no escribe y la Debug Unit sí,
// little-endian y escritura por byte, repetición de direcciones (0x404 es la
// palabra 1) y 500 ciclos aleatorios contra un modelo de palabras con máscara.

module tb_dmem;
    localparam NB_ADDR = 8;
    localparam N_WORDS = 2**NB_ADDR;
    localparam CANT    = 500;
    localparam T_CLK   = 10;

    reg                 i_clk;
    reg                 i_enable;
    reg                 i_we;
    reg  [31:0]         i_addr;
    reg  [3:0]          i_wmask;
    reg  [31:0]         i_wdata;
    wire [31:0]         o_rdata;
    reg                 i_dbg_we;
    reg  [NB_ADDR-1:0]  i_dbg_addr;
    reg  [31:0]         i_dbg_wdata;
    wire [31:0]         o_dbg_rdata;

    // Modelo: la memoria como arreglo de palabras
    reg  [31:0]         ref_mem [0:N_WORDS-1];

    integer errores;
    integer i;
    integer b;

    dmem #(
        .NB_ADDR(NB_ADDR)
    ) u_dmem (
        .i_clk(i_clk),
        .i_enable(i_enable),
        .i_we(i_we),
        .i_addr(i_addr),
        .i_wmask(i_wmask),
        .i_wdata(i_wdata),
        .o_rdata(o_rdata),
        .i_dbg_we(i_dbg_we),
        .i_dbg_addr(i_dbg_addr),
        .i_dbg_wdata(i_dbg_wdata),
        .o_dbg_rdata(o_dbg_rdata)
    );

    initial i_clk = 1'b0;
    always #(T_CLK/2) i_clk = ~i_clk;

    // Aplica en el modelo lo que la memoria tiene que escribir en este flanco
    task actualizar_modelo;
        begin
            if (i_dbg_we)
                ref_mem[i_dbg_addr] = i_dbg_wdata;
            else if (i_enable && i_we)
                for (b = 0; b < 4; b = b + 1)
                    if (i_wmask[b])
                        ref_mem[i_addr[NB_ADDR+1:2]][8*b +: 8] = i_wdata[8*b +: 8];
        end
    endtask

    // Espera el flanco positivo, actualiza el modelo y deja pasar 1 ns para leer
    task flanco;
        begin
            @(posedge i_clk);
            actualizar_modelo;
            #1;
        end
    endtask

    // Deja los dos puertos de escritura en reposo (en el flanco negativo)
    task reposo;
        begin
            @(negedge i_clk);
            i_we     = 1'b0;
            i_dbg_we = 1'b0;
        end
    endtask

    // Escritura desde MEM con la dirección de byte, la máscara y el dato
    task escribir_mem(input en, input [31:0] addr, input [3:0] mask, input [31:0] data);
        begin
            @(negedge i_clk);
            i_enable = en;
            i_we     = 1'b1;
            i_addr   = addr;
            i_wmask  = mask;
            i_wdata  = data;
            flanco;
            reposo;
        end
    endtask

    // Escritura desde la Debug Unit, siempre con el procesador detenido
    task escribir_dbg(input [NB_ADDR-1:0] addr, input [31:0] data);
        begin
            @(negedge i_clk);
            i_enable    = 1'b0;
            i_dbg_we    = 1'b1;
            i_dbg_addr  = addr;
            i_dbg_wdata = data;
            flanco;
            reposo;
        end
    endtask

    task check(input [8*28-1:0] nombre, input [31:0] obtenido, input [31:0] esperado);
        begin
            if (obtenido !== esperado) begin // Un valor indefinido cuenta como distinto
                $display("  ERROR %0s: obtenido %h, esperado %h", nombre, obtenido, esperado);
                errores = errores + 1;
            end
        end
    endtask

    // Lee por los dos puertos sin flanco de por medio y compara con el modelo
    task check_lectura(input [31:0] addr, input [NB_ADDR-1:0] dbg_addr);
        begin
            i_addr     = addr;
            i_dbg_addr = dbg_addr;
            #1;
            check("lectura MEM", o_rdata,     ref_mem[addr[NB_ADDR+1:2]]);
            check("lectura Debug Unit", o_dbg_rdata, ref_mem[dbg_addr]);
        end
    endtask

    initial begin
        errores     = 0;
        i_enable    = 1'b0;
        i_we        = 1'b0;
        i_addr      = 32'd0;
        i_wmask     = 4'b0000;
        i_wdata     = 32'd0;
        i_dbg_we    = 1'b0;
        i_dbg_addr  = {NB_ADDR{1'b0}};
        i_dbg_wdata = 32'd0;

        // Limpieza como la hace la Debug Unit: ceros en las 256 palabras
        for (i = 0; i < N_WORDS; i = i + 1)
            escribir_dbg(i, 32'd0);
        for (i = 0; i < N_WORDS; i = i + 1)
            check_lectura(4*i, i);

        // Lectura asíncrona: antes del flanco todavía está el dato viejo,
        // después del flanco ya está el nuevo, sin esperar otro ciclo
        @(negedge i_clk);
        i_enable = 1'b1;
        i_we     = 1'b1;
        i_addr   = 32'h0000_0014;          // palabra 5
        i_wmask  = 4'b1111;
        i_wdata  = 32'hA5A5_0001;
        #1;
        check("antes del flanco", o_rdata, 32'd0);
        flanco;
        check("despues del flanco", o_rdata, 32'hA5A5_0001);
        reposo;

        // La lectura sigue a la dirección entre flancos
        escribir_mem(1'b1, 32'h0000_0018, 4'b1111, 32'hCAFE_0006);  // palabra 6
        @(negedge i_clk);
        #2;
        i_addr = 32'h0000_0014;
        #1;
        check("lectura sin reloj (5)", o_rdata, 32'hA5A5_0001);
        i_addr = 32'h0000_0018;
        #1;
        check("lectura sin reloj (6)", o_rdata, 32'hCAFE_0006);

        // Con i_enable = 0 MEM no escribe, aunque i_we = 1
        escribir_mem(1'b0, 32'h0000_0020, 4'b1111, 32'hDEAD_BEEF);  // palabra 8
        check_lectura(32'h0000_0020, 8);
        check("MEM con enable 0", o_rdata, 32'd0);

        // Con i_enable = 0 la Debug Unit sí escribe y lee cualquier palabra
        escribir_dbg(9, 32'h1234_5678);
        check_lectura(32'h0000_0024, 9);
        check("escritura Debug Unit", o_dbg_rdata, 32'h1234_5678);
        check_lectura(32'h0000_0000, 5);
        check("volcado palabra 5", o_dbg_rdata, 32'hA5A5_0001);
        check_lectura(32'h0000_0000, 255);

        // Little-endian: sw 0x11223344 en 0x000 deja 0x44 en el byte 0x000
        // y 0x11 en el 0x003 (lo que devolverían lbu 0x000 y lbu 0x003)
        escribir_mem(1'b1, 32'h0000_0000, 4'b1111, 32'h1122_3344);
        check_lectura(32'h0000_0000, 0);
        check("byte 0x000", {24'd0, o_rdata[7:0]},   32'h0000_0044);
        check("byte 0x003", {24'd0, o_rdata[31:24]}, 32'h0000_0011);

        // Escritura por byte (sb 0x77 en 0x002) y por media palabra (sh 0xBEEF en 0x000)
        escribir_mem(1'b1, 32'h0000_0002, 4'b0100, 32'h7777_7777);
        check_lectura(32'h0000_0000, 0);
        check("sb en 0x002", o_rdata, 32'h1177_3344);
        escribir_mem(1'b1, 32'h0000_0000, 4'b0011, 32'hBEEF_BEEF);
        check_lectura(32'h0000_0000, 0);
        check("sh en 0x000", o_rdata, 32'h1177_BEEF);

        // Máscara 0: no escribe nada
        escribir_mem(1'b1, 32'h0000_0000, 4'b0000, 32'hFFFF_FFFF);
        check_lectura(32'h0000_0000, 0);
        check("mascara 0", o_rdata, 32'h1177_BEEF);

        // Repetición de direcciones: 0x404 escribe la palabra 1
        escribir_mem(1'b1, 32'h0000_0404, 4'b1111, 32'h0404_0404);
        check_lectura(32'h0000_0004, 1);
        check("0x404 -> palabra 1", o_dbg_rdata, 32'h0404_0404);
        // Y una dirección con todos los bits altos en 1 cae en la palabra 2
        escribir_mem(1'b1, 32'hFFFF_FC08, 4'b1111, 32'h0000_0808);
        check_lectura(32'h0000_0008, 2);
        check("0xFFFFFC08 -> palabra 2", o_dbg_rdata, 32'h0000_0808);
        // Las direcciones con addr[1:0] != 0 leen la misma palabra
        check_lectura(32'h0000_0007, 1);
        check("lectura 0x007", o_rdata, 32'h0404_0404);

        // Casos aleatorios: en cada ciclo una escritura (de MEM, de la Debug
        // Unit con el procesador detenido o ninguna) y lecturas en direcciones
        // al azar por los dos puertos, contra el modelo
        for (i = 0; i < CANT; i = i + 1) begin
            @(negedge i_clk);
            i_enable    = ($unsigned($random) % 4) != 0;          // 75 % corriendo
            i_we        = $random;
            i_addr      = $random;
            i_wmask     = $random;
            i_wdata     = $random;
            i_dbg_we    = !i_enable && ($unsigned($random) % 2);  // solo detenido
            i_dbg_addr  = $random;
            i_dbg_wdata = $random;
            flanco;
            // La lectura en la dirección recién escrita ya tiene el dato nuevo
            check_lectura(i_addr, i_dbg_addr);
            // Y en otras direcciones al azar
            check_lectura($random, $random);
        end
        reposo;

        // Al final, toda la memoria contra el modelo por el puerto de volcado
        for (i = 0; i < N_WORDS; i = i + 1)
            check_lectura(4*i, i);

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule
