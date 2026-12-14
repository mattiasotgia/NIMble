`timescale 1ns/1ps

// ============================================================================
// Testbench con DUE ACQUISIZIONI e cambio di configurazione tra una e l'altra
//
//   1. START, 6 cicli con config 2 = A*B
//   2. fase FINISHED: si controlla che sia tutto fermo
//   3. si cambia CFG_IDX (ENABLE basso, FINISHED alto) -> la config attiva
//      NON cambia ancora
//   4. nuovo START, 4 cicli con config 3 = A+B (RESULT_INDEX riparte da 0)
//
// Gli stimoli sono gli stessi, con schema che si ripete ogni 3 cicli
// (k = numero del ciclo dentro la propria acquisizione):
//
//   k%3 | stimolo                                      | A*B | A+B
//   ----+----------------------------------------------+-----+-----
//    0  | AB sovrapposti, A da solo, AB sovrapposti    |  2  |  3
//    1  | A da solo, poi A e B non sovrapposti         |  0  |  3
//    2  | AB sovrapposti x3, poi B da solo             |  3  |  4
//
// File necessari nella cartella di simulazione: catalogo.mem
// ============================================================================
module Telescope_tb_2cfg;

    localparam CLK_PERIOD       = 8;              // ns
    localparam [63:0] FAKE_FREQ = 64'd2000;         // TIME=1 -> 300 clock per ciclo
    localparam integer PRE      = 8;
    localparam integer DISP     = 8;
    localparam integer POST     = 8;
    localparam integer N_AND    = 6;               // cicli della 1a acquisizione
    localparam integer N_OR     = 4;               // cicli della 2a acquisizione
    localparam [6:0] CFG_AND    = 7'd2;            // A*B  (vedi catalogo.txt)
    localparam [6:0] CFG_OR     = 7'd3;            // A+B  (vedi catalogo.txt)

    reg         CLK       = 1'b0;
    reg         RESETb    = 1'b0;
    reg         START     = 1'b0;
    reg  [31:0] TIME      = 32'd1;
    reg  [31:0] N_CYCLES  = N_AND;
    reg  [5:0]  HIT_ASYNC = 6'd0;
    reg  [6:0]  CFG_IDX   = CFG_AND;

    wire [6:0]  CFG_ACTIVE;
    wire        RESULT_VALID;
    wire [31:0] RESULT;
    wire [31:0] RESULT_INDEX;
    wire        FINISHED;
    wire        ENABLE;
    wire        TRIG;

    CoincidenceAcquisition #(
        .CLK_FREQ_HZ    (FAKE_FREQ),
        .PRE_SLEEP_CLK  (PRE),
        .DISPLAY_CLK    (DISP),
        .POST_SLEEP_CLK (POST)
    ) dut (
        .CLK          (CLK),
        .RESETb       (RESETb),
        .START        (START),
        .TIME         (TIME),
        .N_CYCLES     (N_CYCLES),
        .HIT_ASYNC    (HIT_ASYNC),
        .CFG_IDX      (CFG_IDX),
        .CFG_ACTIVE   (CFG_ACTIVE),
        .RESULT_VALID (RESULT_VALID),
        .RESULT       (RESULT),
        .RESULT_INDEX (RESULT_INDEX),
        .FINISHED     (FINISHED),
        .ENABLE       (ENABLE),
        .TRIG         (TRIG)
    );

    always #(CLK_PERIOD/2) CLK = ~CLK;

    // ------------------------------------------------------------------------
    // Eventi sulle barre (A = bit 0, B = bit 1). Impulsi di ~20 clock.
    // ------------------------------------------------------------------------
    // A: 0..640 ns, B: 160..800 ns -> sovrapposti. Per A+B e' un unico impulso.
    task evento_AB;
        begin
            HIT_ASYNC[0] = 1'b1;
            #160;
            HIT_ASYNC[1] = 1'b1;
            #480;
            HIT_ASYNC[0] = 1'b0;
            #160;
            HIT_ASYNC[1] = 1'b0;
        end
    endtask

    task solo_A;
        begin
            HIT_ASYNC[0] = 1'b1;
            #640;
            HIT_ASYNC[0] = 1'b0;
        end
    endtask

    task solo_B;
        begin
            HIT_ASYNC[1] = 1'b1;
            #640;
            HIT_ASYNC[1] = 1'b0;
        end
    endtask

    // A poi B, senza sovrapposizione: per A+B sono due impulsi distinti.
    task A_poi_B;
        begin
            HIT_ASYNC[0] = 1'b1;
            #400;
            HIT_ASYNC[0] = 1'b0;
            #640;
            HIT_ASYNC[1] = 1'b1;
            #400;
            HIT_ASYNC[1] = 1'b0;
        end
    endtask

    // ------------------------------------------------------------------------
    // Valori attesi: e_or = 0 -> A*B, e_or = 1 -> A+B
    // ------------------------------------------------------------------------
    function [31:0] atteso_ciclo;
        input integer e_or;
        input integer kk;
        begin
            if (e_or == 0) begin
                case (kk % 3)
                    0:       atteso_ciclo = 32'd2;
                    1:       atteso_ciclo = 32'd0;
                    default: atteso_ciclo = 32'd3;
                endcase
            end else begin
                case (kk % 3)
                    0:       atteso_ciclo = 32'd3;
                    1:       atteso_ciclo = 32'd3;
                    default: atteso_ciclo = 32'd4;
                endcase
            end
        end
    endfunction

    // ------------------------------------------------------------------------
    // Controlli comuni
    // ------------------------------------------------------------------------
    integer errori = 0;
    integer validi = 0;

    task controlla_zero;                 // RESULT, RESULT_INDEX, RESULT_VALID a 0
        input [255:0] dove;
        begin
            if (RESULT_INDEX !== 32'd0 || RESULT !== 32'd0 || RESULT_VALID !== 1'b0) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE %0s: indice=%0d result=%0d valid=%b (attesi tutti 0)",
                         $time, dove, RESULT_INDEX, RESULT, RESULT_VALID);
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Una acquisizione completa: START, poi n cicli con stimoli e controlli.
    //   cfg_att : configurazione che CFG_ACTIVE deve avere durante i cicli
    //   e_or    : 0 -> valori attesi di A*B, 1 -> valori attesi di A+B
    // CFG_IDX e N_CYCLES vanno impostati prima di chiamarla.
    // ------------------------------------------------------------------------
    task acquisizione;
        input [6:0]   cfg_att;
        input integer n;
        input integer e_or;
        integer kk;
        begin
            @(posedge CLK); START = 1'b1;
            repeat (2) @(posedge CLK);
            START = 1'b0;

            if (FINISHED !== 1'b0) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE: FINISHED ancora alto dopo START", $time);
            end

            for (kk = 0; kk < n; kk = kk + 1) begin
                @(posedge ENABLE);
                #1;
                controlla_zero("a inizio ciclo");
                #1006;                                   // 1007 ns dopo ENABLE
                case (kk % 3)
                    0: begin
                        evento_AB;      #800;
                        solo_A;         #800;
                        evento_AB;
                    end
                    1: begin
                        solo_A;         #800;
                        A_poi_B;
                    end
                    2: begin
                        evento_AB;      #1200;
                        evento_AB;      #1200;
                        evento_AB;      #800;
                        solo_B;
                    end
                endcase

                // stimoli finiti, il ciclo e' ancora in corso
                if (ENABLE !== 1'b1) begin
                    errori = errori + 1;
                    $display("[%0t ns] ERRORE testbench: stimoli oltre la fine del ciclo %0d", $time, kk);
                end
                controlla_zero("durante il ciclo");
                if (CFG_ACTIVE !== cfg_att) begin
                    errori = errori + 1;
                    $display("[%0t ns] ERRORE ciclo %0d: CFG_ACTIVE=%0d (attesa %0d)",
                             $time, kk, CFG_ACTIVE, cfg_att);
                end

                // display
                @(posedge RESULT_VALID);
                #(CLK_PERIOD * DISP / 2);
                validi = validi + 1;
                if (RESULT_VALID !== 1'b1 || RESULT_INDEX !== kk || RESULT !== atteso_ciclo(e_or, kk)) begin
                    errori = errori + 1;
                    $display("[%0t ns] ERRORE display ciclo %0d (cfg %0d): valid=%b indice=%0d conteggio=%0d (atteso indice=%0d conteggio=%0d)",
                             $time, kk, CFG_ACTIVE, RESULT_VALID, RESULT_INDEX, RESULT, kk, atteso_ciclo(e_or, kk));
                end else begin
                    $display("[%0t ns] ok     ciclo %0d (cfg %0d): conteggio=%0d",
                             $time, kk, CFG_ACTIVE, RESULT);
                end
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Sequenza del test
    // ------------------------------------------------------------------------
    initial begin
        RESETb = 1'b0;
        repeat (10) @(posedge CLK);
        RESETb = 1'b1;
        repeat (5) @(posedge CLK);

        // ---- 1a acquisizione: A*B -------------------------------------------
        $display("--- acquisizione 1: config %0d (A*B), %0d cicli ---", CFG_AND, N_AND);
        acquisizione(CFG_AND, N_AND, 0);

        // ---- fase FINISHED: tutto fermo --------------------------------------
        wait (FINISHED);
        repeat (20) @(posedge CLK);
        controlla_zero("in FINISHED");
        if (ENABLE !== 1'b0) begin
            errori = errori + 1;
            $display("ERRORE: ENABLE alto in FINISHED");
        end
        $display("[%0t ns] FINISHED, risultati a 0", $time);

        // ---- cambio configurazione (ENABLE basso) ----------------------------
        CFG_IDX  = CFG_OR;
        N_CYCLES = N_OR;
        repeat (20) @(posedge CLK);
        if (CFG_ACTIVE !== CFG_AND) begin
            errori = errori + 1;
            $display("ERRORE: la config e' cambiata con ENABLE basso (CFG_ACTIVE=%0d)", CFG_ACTIVE);
        end
        $display("[%0t ns] CFG_IDX portato a %0d, CFG_ACTIVE ancora %0d (corretto)",
                 $time, CFG_IDX, CFG_ACTIVE);

        // ---- 2a acquisizione: A+B --------------------------------------------
        $display("--- acquisizione 2: config %0d (A+B), %0d cicli ---", CFG_OR, N_OR);
        acquisizione(CFG_OR, N_OR, 1);

        wait (FINISHED);
        repeat (20) @(posedge CLK);
        controlla_zero("in FINISHED finale");

        if (errori == 0 && validi == N_AND + N_OR)
            $display("TEST SUPERATO (%0d + %0d cicli, 2 acquisizioni)", N_AND, N_OR);
        else
            $display("TEST FALLITO: %0d errori", errori);
        $finish;
    end

    // watchdog
    initial begin
        #1_000_000;
        $display("TIMEOUT: la simulazione non e' arrivata alla fine");
        $finish;
    end

    //initial begin
    //    $dumpfile("tb_CoincidenceAcquisition_2cfg.vcd");
    //    $dumpvars(0, tb_CoincidenceAcquisition_2cfg);
    //end

endmodule