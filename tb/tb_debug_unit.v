`timescale 1ns / 1ps
`default_nettype none
// Verifica debug_unit sin la UART: tasks que ponen bytes en r_data/rx_empty y
// guardan lo que sale por w_data/wr. tx_full se queda en 1 unos ciclos después
// de cada wr, como si el transmisor estuviera ocupado. Un procesador falso
// levanta o_halt después de halt_en ciclos con cpu_enable (verificacion.md).
// "cargado" se fuerza desde el test bench hasta que exista el comando L (M5-2).

module tb_debug_unit;
    localparam WATCHDOG = 20;

    reg          clk;
    reg          reset;
    reg  [7:0]   r_data;
    reg          rx_empty;
    reg          tx_full;
    wire         rd;
    wire         wr;
    wire [7:0]   w_data;
    wire         cpu_enable;
    wire         cpu_reset;

    // Bytes recibidos de la Debug Unit
    reg  [7:0]   rx_buf [0:1023];
    integer      rx_cnt;
    integer      errores;
    integer      espera;

    // Procesador falso: cuenta ciclos habilitados y levanta halt
    integer      ciclos_cpu;
    integer      halt_en;
    reg          ilegal;
    wire         halt = (ciclos_cpu >= halt_en);

    debug_unit #(.WATCHDOG_CYCLES(WATCHDOG)) u_debug_unit (
        .i_clk(clk),
        .i_reset(reset),
        .i_r_data(r_data),
        .o_rd(rd),
        .i_rx_empty(rx_empty),
        .o_w_data(w_data),
        .o_wr(wr),
        .i_tx_full(tx_full),
        .o_cpu_enable(cpu_enable),
        .o_cpu_reset(cpu_reset),
        .o_imem_we(),
        .o_imem_waddr(),
        .o_imem_wdata(),
        .o_dbg_dmem_we(),
        .o_dbg_dmem_addr(),
        .o_dbg_dmem_wdata(),
        .i_dbg_dmem_rdata(32'd0),
        .o_dbg_reg_addr(),
        .i_dbg_reg_data(32'd0),
        .i_pc(32'd0),
        .i_ifid(97'd0),
        .i_idex(194'd0),
        .i_exmem(112'd0),
        .i_memwb(107'd0),
        .i_halt(halt),
        .i_halt_illegal(ilegal),
        .i_dmem_write(1'b0),
        .i_dmem_waddr(8'd0)
    );

    always #5 clk = ~clk;

    // Lado TX de la interfaz: guarda el byte y queda ocupado 3 ciclos
    always @(posedge clk) begin
        if (reset || cpu_reset)
            ciclos_cpu <= 0;
        else if (cpu_enable && !halt)
            ciclos_cpu <= ciclos_cpu + 1;

        if (wr) begin
            if (tx_full) begin
                $display("  ERROR wr con tx_full = 1");
                errores = errores + 1;
            end
            rx_buf[rx_cnt] <= w_data;
            rx_cnt         <= rx_cnt + 1;
            tx_full        <= 1'b1;
            espera         <= 3;
        end
        else if (espera > 0)
            espera <= espera - 1;
        else
            tx_full <= 1'b0;
    end

    // Manda un byte: queda disponible hasta que la Debug Unit lo lee con rd
    task enviar(input [7:0] b);
        begin
            @(negedge clk);
            r_data   = b;
            rx_empty = 1'b0;
            #1;
            while (!rd) begin       // se mira rd lejos del flanco
                @(negedge clk);
                #1;
            end
            @(posedge clk);         // en este flanco la Debug Unit lo lee
            #1 rx_empty = 1'b1;
        end
    endtask

    // Espera n bytes de respuesta (con límite de ciclos)
    task esperar(input integer n);
        integer t;
        begin
            t = 0;
            while (rx_cnt < n && t < 1000) begin
                @(posedge clk);
                t = t + 1;
            end
            repeat (10) @(posedge clk);     // no tiene que llegar nada más
        end
    endtask

    // Compara la respuesta con hasta 2 bytes esperados y la descarta
    task check(input integer n, input [7:0] b0, input [7:0] b1);
        begin
            esperar(n);
            if (rx_cnt != n || rx_buf[0] !== b0 || (n > 1 && rx_buf[1] !== b1)) begin
                $display("  ERROR respuesta de %0d bytes: %h %h (esperado %0d bytes: %h %h)",
                         rx_cnt, rx_buf[0], rx_buf[1], n, b0, b1);
                errores = errores + 1;
            end
            if (cpu_enable) begin
                $display("  ERROR cpu_enable = 1 en IDLE");
                errores = errores + 1;
            end
            rx_cnt = 0;
        end
    endtask

    // Reinicia el procesador falso con un nuevo programa
    task programa(input integer n, input il);
        begin
            @(negedge clk);
            ciclos_cpu = 0;
            halt_en    = n;
            ilegal     = il;
        end
    endtask

    // Compara el contador de ciclos de la Debug Unit
    task check_ciclos(input integer esperado);
        begin
            if (u_debug_unit.ciclos !== esperado || ciclos_cpu !== esperado) begin
                $display("  ERROR ciclos: debug_unit %0d, cpu %0d (esperado %0d)",
                         u_debug_unit.ciclos, ciclos_cpu, esperado);
                errores = errores + 1;
            end
        end
    endtask

    initial begin
        halt_en  = 5;
        ilegal   = 1'b0;
        errores  = 0;
        rx_cnt   = 0;
        espera   = 0;
        clk      = 0;
        r_data   = 8'd0;
        rx_empty = 1'b1;
        tx_full  = 1'b0;
        reset    = 1'b1;
        repeat (2) @(posedge clk);
        #1 reset = 1'b0;

        // Ping
        enviar("P");  check(1, 8'h4B, 8'h00);

        // Comando desconocido
        enviar(8'h00); check(2, 8'h45, 8'h01);
        enviar("Z");   check(2, 8'h45, 8'h01);
        enviar(8'hA5); check(2, 8'h45, 8'h01);

        // Varios comandos seguidos
        enviar("P");   check(1, 8'h4B, 8'h00);
        enviar("P");   check(1, 8'h4B, 8'h00);
        enviar("q");   check(2, 8'h45, 8'h01);
        enviar("P");   check(1, 8'h4B, 8'h00);

        // R y S sin programa cargado
        enviar("R");   check(2, 8'h45, 8'h03);
        enviar("S");   check(2, 8'h45, 8'h03);
        check_ciclos(0);

        force u_debug_unit.cargado = 1'b1;

        // R hasta HALT
        programa(5, 0);
        enviar("R");   check(2, 8'hA5, 8'h02);
        check_ciclos(5);

        // R o S con el programa terminado: 0x05 y el contador no cambia
        enviar("R");   check(2, 8'hA5, 8'h05);
        enviar("S");   check(2, 8'hA5, 8'h05);
        check_ciclos(5);

        // R hasta una instrucción ilegal
        force u_debug_unit.ciclos = 32'd0;
        release u_debug_unit.ciclos;
        programa(3, 1);
        enviar("R");   check(2, 8'hA5, 8'h03);
        check_ciclos(3);

        // R hasta el watchdog
        force u_debug_unit.ciclos = 32'd0;
        release u_debug_unit.ciclos;
        programa(1000, 0);
        enviar("R");   check(2, 8'hA5, 8'h04);
        check_ciclos(WATCHDOG);

        // S: un ciclo por comando, el último termina con HALT
        force u_debug_unit.ciclos = 32'd0;
        release u_debug_unit.ciclos;
        programa(3, 0);
        enviar("S");   check(2, 8'hA5, 8'h01);  check_ciclos(1);
        enviar("S");   check(2, 8'hA5, 8'h01);  check_ciclos(2);
        enviar("S");   check(2, 8'hA5, 8'h02);  check_ciclos(3);
        enviar("S");   check(2, 8'hA5, 8'h05);  check_ciclos(3);

        // Después de ejecutar sigue respondiendo Ping
        enviar("P");   check(1, 8'h4B, 8'h00);

        if (errores == 0)
            $display("  RESULTADO        : TEST PASSED");
        else
            $display("  RESULTADO        : TEST FAILED (%0d errores)", errores);
        $finish;
    end
endmodule

`default_nettype wire
