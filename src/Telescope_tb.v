`timescale 1ns/1ps

// ============================================================================
// Testbench di CoincidenceAcquisition (versione rapida, molti cicli, fasi separate)
//
// - clock a 31,25 MHz (32 ns)
// - CLK_FREQ_HZ finto = 300, con TIME = 1 -> ogni ciclo dura 300 clock (9,6 us)
// - configurazione 2 = A*B (vedi catalogo.txt)
// - sequenza per ogni ciclo: ciclo -> sleep -> display -> sleep -> ciclo dopo
// - 10 cicli, con schema che si ripete ogni 3 cicli:
//       k%3 == 0 -> due coincidenze A*B + un A da solo      -> atteso 2
//       k%3 == 1 -> un A da solo + A e B non sovrapposti    -> atteso 0
//       k%3 == 2 -> tre coincidenze A*B                     -> atteso 3
//
// File necessari nella cartella di simulazione: catalogo.mem
// ============================================================================
module tb_CoincidenceAcquisition;

    localparam CLK_PERIOD       = 8;              // ns
    localparam [63:0] FAKE_FREQ = 64'd2500;         // TIME=1 -> 300 clock
    localparam integer N_CICLI  = 10;
    localparam integer PRE      = 8;               // sleep prima del display (clk)
    localparam integer DISP     = 8;               // durata display (clk)
    localparam integer POST     = 8;               // sleep dopo il display (clk)

    reg         CLK       = 1'b0;
    reg         RESETb    = 1'b0;
    reg         START     = 1'b0;
    reg  [31:0] TIME      = 32'd1;
    reg  [31:0] N_CYCLES  = N_CICLI;
    reg  [5:0]  HIT_ASYNC = 6'd0;
    reg  [6:0]  CFG_IDX   = 7'd2;                  // A*B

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
    // A: 0..640 ns, B: 160..800 ns -> sovrapposti per 480 ns. Durata 800 ns.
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

    // Solo A, 640 ns: non deve contare con A*B.
    task solo_A;
        begin
            HIT_ASYNC[0] = 1'b1;
            #640;
            HIT_ASYNC[0] = 1'b0;
        end
    endtask

    // A poi B, senza sovrapposizione: non deve contare con A*B.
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
    // Stimoli: uno schema per ciclo, partendo dalla salita di ENABLE.
    // L'offset di 7 ns rende gli impulsi non allineati al clock.
    // Tutto deve finire entro 9600 ns (durata del ciclo).
    // ------------------------------------------------------------------------
    integer k;
    initial begin
        RESETb = 1'b0;
        repeat (10) @(posedge CLK);
        RESETb = 1'b1;
        repeat (5) @(posedge CLK);

        @(posedge CLK); START = 1'b1;
        repeat (2) @(posedge CLK);
        START = 1'b0;

        for (k = 0; k < N_CICLI; k = k + 1) begin
            @(posedge ENABLE);
            #1007;
            case (k % 3)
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
                    evento_AB;
                end
            endcase
        end
    end

    // ------------------------------------------------------------------------
    // Controllo dei tempi delle fasi
    //   - il display parte almeno PRE clock dopo la fine di ENABLE
    //   - il display dura esattamente DISP clock
    //   - il ciclo dopo parte almeno POST clock dopo la fine del display
    // ------------------------------------------------------------------------
    integer errori = 0;
    integer t_en_fall   = 0;
    integer t_val_rise  = 0;
    integer t_val_fall  = 0;
    reg     dopo_display = 1'b0;

    always @(negedge ENABLE) t_en_fall = $time;

    always @(posedge RESULT_VALID) begin
        t_val_rise = $time;
        if (t_val_rise - t_en_fall < PRE * CLK_PERIOD) begin
            errori = errori + 1;
            $display("[%0t ns] ERRORE: sleep prima del display = %0d ns (minimo %0d)",
                     $time, t_val_rise - t_en_fall, PRE * CLK_PERIOD);
        end
    end

    always @(negedge RESULT_VALID) begin
        if (t_val_rise != 0) begin
            t_val_fall   = $time;
            dopo_display = 1'b1;
            if (t_val_fall - t_val_rise != DISP * CLK_PERIOD) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE: durata display = %0d ns (attesi %0d)",
                         $time, t_val_fall - t_val_rise, DISP * CLK_PERIOD);
            end
        end
    end

    always @(posedge ENABLE) begin
        if (dopo_display) begin
            dopo_display = 1'b0;
            if ($time - t_val_fall < POST * CLK_PERIOD) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE: sleep dopo il display = %0d ns (minimo %0d)",
                         $time, $time - t_val_fall, POST * CLK_PERIOD);
            end
        end
    end

    // ------------------------------------------------------------------------
    // Controllo dei valori
    //   fuori dal display : RESULT_INDEX == 0, RESULT == 0, RESULT_VALID == 0
    //   durante il display: RESULT_INDEX == j (ciclo appena concluso),
    //                       RESULT == atteso, RESULT_VALID == 1
    //   dopo FINISHED     : di nuovo tutto a 0
    // ------------------------------------------------------------------------
    integer validi = 0;
    integer j;
    reg [31:0] atteso;

    task controlla_fuori_display;
        input integer jj;
        begin
            if (RESULT_INDEX !== 32'd0 || RESULT !== 32'd0 || RESULT_VALID !== 1'b0) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE durante ciclo %0d: indice=%0d result=%0d valid=%b (attesi tutti 0)",
                         $time, jj, RESULT_INDEX, RESULT, RESULT_VALID);
            end
        end
    endtask

    initial begin
        for (j = 0; j < N_CICLI; j = j + 1) begin
            case (j % 3)
                0: atteso = 32'd2;
                1: atteso = 32'd0;
                default: atteso = 32'd3;
            endcase

            // inizio ciclo j, poi meta' ciclo: tutto a 0
            @(posedge ENABLE);
            #1;
            controlla_fuori_display(j);
            #6000;
            controlla_fuori_display(j);

            // display: una volta che e' partito, e a meta' della sua durata
            @(posedge RESULT_VALID);
            #(CLK_PERIOD * DISP / 2);
            validi = validi + 1;
            if (RESULT_VALID !== 1'b1 || RESULT_INDEX !== j || RESULT !== atteso) begin
                errori = errori + 1;
                $display("[%0t ns] ERRORE display ciclo %0d: valid=%b indice=%0d conteggio=%0d (atteso indice=%0d conteggio=%0d)",
                         $time, j, RESULT_VALID, RESULT_INDEX, RESULT, j, atteso);
            end else begin
                $display("[%0t ns] ok     ciclo %0d: conteggio=%0d", $time, j, RESULT);
            end
        end

        // dopo l'ultimo display FINISHED sale e i risultati sono tornati a 0
        wait (FINISHED);
        repeat (20) @(posedge CLK);
        if (RESULT_VALID !== 1'b0 || RESULT !== 32'd0 || RESULT_INDEX !== 32'd0) begin
            errori = errori + 1;
            $display("ERRORE dopo FINISHED: indice=%0d result=%0d valid=%b (attesi 0)",
                     RESULT_INDEX, RESULT, RESULT_VALID);
        end

        if (errori == 0 && validi == N_CICLI)
            $display("TEST SUPERATO (%0d cicli)", validi);
        else
            $display("TEST FALLITO: %0d errori", errori);
        $finish;
    end

    // watchdog (10 cicli = ~100 us, il limite e' molto piu' largo)
    initial begin
        #1_000_000;
        $display("TIMEOUT: la simulazione non e' arrivata alla fine");
        $finish;
    end

    //initial begin
    //    $dumpfile("tb_CoincidenceAcquisition.vcd");
    //    $dumpvars(0, tb_CoincidenceAcquisition);
    //end

endmodule


//`timescale 1ns/1ps
//
//// ============================================================================
//// Testbench di CoincidenceAcquisition (versione rapida, molti cicli)
////
//// - clock a 31,25 MHz (32 ns)
//// - CLK_FREQ_HZ finto = 300, con TIME = 1 -> ogni ciclo dura 300 clock (9,6 us)
//// - configurazione 2 = A*B (vedi catalogo.txt)
//// - 10 cicli, con schema che si ripete ogni 3 cicli:
////       k%3 == 0 -> due coincidenze A*B + un A da solo      -> atteso 2
////       k%3 == 1 -> un A da solo + A e B non sovrapposti    -> atteso 0
////       k%3 == 2 -> tre coincidenze A*B                     -> atteso 3
////
//// File necessari nella cartella di simulazione: catalogo.mem
//// ============================================================================
//module Telescope_tb;
//
//    localparam CLK_PERIOD       = 8;              // ns
//    localparam [63:0] FAKE_FREQ = 64'd3000;         // TIME=1 -> 300 clock
//    localparam integer N_CICLI  = 10;
//
//    reg         CLK       = 1'b0;
//    reg         RESETb    = 1'b0;
//    reg         START     = 1'b0;
//    reg  [31:0] TIME      = 32'd1;
//    reg  [31:0] N_CYCLES  = N_CICLI;
//    reg  [5:0]  HIT_ASYNC = 6'd0;
//    reg  [6:0]  CFG_IDX   = 7'd2;                  // A*B
//
//    wire [6:0]  CFG_ACTIVE;
//    wire        RESULT_VALID;
//    wire [31:0] RESULT;
//    wire [31:0] RESULT_INDEX;
//    wire        FINISHED;
//    wire        ENABLE;
//    wire        TRIG;
//
//    CoincidenceAcquisition #(.CLK_FREQ_HZ(FAKE_FREQ)) dut (
//        .CLK          (CLK),
//        .RESETb       (RESETb),
//        .START        (START),
//        .TIME         (TIME),
//        .N_CYCLES     (N_CYCLES),
//        .HIT_ASYNC    (HIT_ASYNC),
//        .CFG_IDX      (CFG_IDX),
//        .CFG_ACTIVE   (CFG_ACTIVE),
//        .RESULT_VALID (RESULT_VALID),
//        .RESULT       (RESULT),
//        .RESULT_INDEX (RESULT_INDEX),
//        .FINISHED     (FINISHED),
//        .ENABLE       (ENABLE),
//        .TRIG         (TRIG)
//    );
//
//    always #(CLK_PERIOD/2) CLK = ~CLK;
//
//    // ------------------------------------------------------------------------
//    // Eventi sulle barre (A = bit 0, B = bit 1). Impulsi di ~20 clock.
//    // ------------------------------------------------------------------------
//    // A: 0..640 ns, B: 160..800 ns -> sovrapposti per 480 ns. Durata 800 ns.
//    task evento_AB;
//        begin
//            HIT_ASYNC[0] = 1'b1;
//            #160;
//            HIT_ASYNC[1] = 1'b1;
//            #480;
//            HIT_ASYNC[0] = 1'b0;
//            #160;
//            HIT_ASYNC[1] = 1'b0;
//        end
//    endtask
//
//    // Solo A, 640 ns: non deve contare con A*B.
//    task solo_A;
//        begin
//            HIT_ASYNC[0] = 1'b1;
//            #640;
//            HIT_ASYNC[0] = 1'b0;
//        end
//    endtask
//
//    // A poi B, senza sovrapposizione: non deve contare con A*B.
//    task A_poi_B;
//        begin
//            HIT_ASYNC[0] = 1'b1;
//            #400;
//            HIT_ASYNC[0] = 1'b0;
//            #640;
//            HIT_ASYNC[1] = 1'b1;
//            #400;
//            HIT_ASYNC[1] = 1'b0;
//        end
//    endtask
//
//    // ------------------------------------------------------------------------
//    // Stimoli: uno schema per ciclo, partendo dalla salita di ENABLE.
//    // L'offset di 7 ns rende gli impulsi non allineati al clock.
//    // Tutto deve finire entro 9600 ns (durata del ciclo).
//    // ------------------------------------------------------------------------
//    integer k;
//    initial begin
//        RESETb = 1'b0;
//        repeat (10) @(posedge CLK);
//        RESETb = 1'b1;
//        repeat (5) @(posedge CLK);
//
//        @(posedge CLK); START = 1'b1;
//        repeat (2) @(posedge CLK);
//        START = 1'b0;
//
//        for (k = 0; k < N_CICLI; k = k + 1) begin
//            @(posedge ENABLE);
//            #1007;
//            case (k % 3)
//                0: begin
//                    evento_AB;      #800;
//                    solo_A;         #800;
//                    evento_AB;
//                end
//                1: begin
//                    solo_A;         #800;
//                    A_poi_B;
//                end
//                2: begin
//                    evento_AB;      #1200;
//                    evento_AB;      #1200;
//                    evento_AB;
//                end
//            endcase
//        end
//    end
//
//    // ------------------------------------------------------------------------
//    // Controlli
//    //   durante il ciclo   : RESULT_INDEX == 0, RESULT == 0, RESULT_VALID == 0
//    //   fase tra due cicli : RESULT_INDEX == j (ciclo appena concluso),
//    //                        RESULT == atteso, RESULT_VALID == 1
//    //   dopo FINISHED      : tutto fermo sull'ultimo ciclo
//    // ------------------------------------------------------------------------
//    integer errori = 0;
//    integer validi = 0;
//    integer j;
//    reg [31:0] atteso;
//
//    task controlla_fuori_fase;
//        input integer jj;
//        begin
//            if (RESULT_INDEX !== 32'd0 || RESULT !== 32'd0 || RESULT_VALID !== 1'b0) begin
//                errori = errori + 1;
//                $display("[%0t ns] ERRORE durante ciclo %0d: indice=%0d result=%0d valid=%b (attesi tutti 0)",
//                         $time, jj, RESULT_INDEX, RESULT, RESULT_VALID);
//            end
//        end
//    endtask
//
//    initial begin
//        for (j = 0; j < N_CICLI; j = j + 1) begin
//            case (j % 3)
//                0: atteso = 32'd2;
//                1: atteso = 32'd0;
//                default: atteso = 32'd3;
//            endcase
//
//            // inizio ciclo j: tutto gia' azzerato; poi a meta' ciclo
//            @(posedge ENABLE);
//            #1;
//            controlla_fuori_fase(j);
//            #6000;
//            controlla_fuori_fase(j);
//
//            // fase tra un ciclo e l'altro
//            @(posedge RESULT_VALID);
//            #1;
//            validi = validi + 1;
//            if (RESULT_INDEX !== j || RESULT !== atteso) begin
//                errori = errori + 1;
//                $display("[%0t ns] ERRORE fine ciclo %0d: indice=%0d conteggio=%0d (atteso indice=%0d conteggio=%0d)",
//                         $time, j, RESULT_INDEX, RESULT, j, atteso);
//            end else begin
//                $display("[%0t ns] ok     ciclo %0d: conteggio=%0d", $time, j, RESULT);
//            end
//        end
//
//        // dopo l'ultimo ciclo FINISHED sale e i valori restano fermi
//        wait (FINISHED);
//        repeat (20) @(posedge CLK);
//        if (RESULT !== atteso || RESULT_INDEX !== N_CICLI - 1 || RESULT_VALID !== 1'b1) begin
//            errori = errori + 1;
//            $display("ERRORE dopo FINISHED: indice=%0d result=%0d valid=%b", RESULT_INDEX, RESULT, RESULT_VALID);
//        end
//
//        if (errori == 0 && validi == N_CICLI)
//            $display("TEST SUPERATO (%0d cicli)", validi);
//        else
//            $display("TEST FALLITO: %0d errori", errori);
//        $finish;
//    end
//
//    // watchdog (10 cicli = ~100 us, il limite e' molto piu' largo)
//    initial begin
//        #1_000_000;
//        $display("TIMEOUT: la simulazione non e' arrivata alla fine");
//        $finish;
//    end
//
//    //initial begin
//    //    $dumpfile("tb_CoincidenceAcquisition.vcd");
//    //    $dumpvars(0, tb_CoincidenceAcquisition);
//    //end
//
//endmodule

