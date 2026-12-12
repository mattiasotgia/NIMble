// ============================================================================
// Top: controllo a N cicli + catena di coincidenza
//
//   HIT_ASYNC -> Sync6 -> CoincidenceEngine -> EdgeDetect -> Counter32
//                                   ^               ^            ^
//                                 ENABLE          ENABLE     CLEAR_COUNTER
//                                   \______________|____________/
//                                         RunningMultiCycleControl
//
// Uso:
//   1. imposta TIME, N_CYCLES, CFG_IDX (stabili per tutta l'acquisizione)
//   2. dai un impulso a START (e' il CLEAR del controllo): l'acquisizione parte
//      un clock dopo che START torna a 0
//   3. ogni ciclo e' seguito da: sleep (PRE_SLEEP_CLK) -> display dei risultati
//      (DISPLAY_CLK) -> sleep (POST_SLEEP_CLK) -> ciclo successivo.
//      RESULT_VALID, RESULT e RESULT_INDEX sono diversi da 0 solo durante il
//      display: RESULT sono le coincidenze del ciclo appena concluso e
//      RESULT_INDEX il suo numero (da 0). Fuori dal display sono tutti a 0.
//   4. FINISHED sale dopo il display e il secondo sleep dell'ultimo ciclo
//
// Richiede: Sync6, CoincidenceEngine, EdgeDetect, Counter32 (con le correzioni
// indicate), RunningOneCycleControl, RunningMultiCycleControl, catalogo.mem
// ============================================================================
module CoincidenceAcquisition #(
    parameter [63:0] CLK_FREQ_HZ    = 64'd31_250_000,
    parameter [31:0] PRE_SLEEP_CLK  = 32'd8,
    parameter [31:0] DISPLAY_CLK    = 32'd8,
    parameter [31:0] POST_SLEEP_CLK = 32'd8
)(
    input  wire        CLK,
    input  wire        RESETb,

    // controllo acquisizione
    input  wire        START,           // impulso: avvia (e' il CLEAR del controllo)
    input  wire [31:0] TIME,            // durata di ogni ciclo, in secondi
    input  wire [31:0] N_CYCLES,        // numero di cicli

    // coincidenza
    input  wire [5:0]  HIT_ASYNC,       // uscite dei discriminatori (A = bit 0)
    input  wire [6:0]  CFG_IDX,         // numero configurazione 1..107
    output wire [6:0]  CFG_ACTIVE,      // configurazione attiva

    // risultati
    output reg         RESULT_VALID,    // 1 solo durante il display (DISPLAY_CLK clk)
    output reg  [31:0] RESULT,          // coincidenze del ciclo appena concluso (0 fuori display)
    output reg  [31:0] RESULT_INDEX,    // numero (da 0) di quel ciclo (0 fuori display)
    output wire        FINISHED,        // tutti i cicli completati

    // utili per debug / ILA
    output wire        ENABLE,
    output wire        TRIG
);

    wire        clear_counter;
    wire        cycle_done;
    wire        display;
    wire [31:0] cycle_index;
    wire [5:0]  hit;
    wire        event_pulse;
    wire [31:0] count;

    // ---- controllo a N cicli -------------------------------------------------
    RunningMultiCycleControl #(
        .CLK_FREQ_HZ    (CLK_FREQ_HZ),
        .PRE_SLEEP_CLK  (PRE_SLEEP_CLK),
        .DISPLAY_CLK    (DISPLAY_CLK),
        .POST_SLEEP_CLK (POST_SLEEP_CLK)
    ) u_ctrl (
        .CLK           (CLK),
        .RESETb        (RESETb),
        .CLEAR         (START),
        .TIME          (TIME),
        .N_CYCLES      (N_CYCLES),
        .ENABLE        (ENABLE),
        .CLEAR_COUNTER (clear_counter),
        .CYCLE_DONE    (cycle_done),
        .DISPLAY       (display),
        .CYCLE_INDEX   (cycle_index),
        .FINISHED      (FINISHED)
    );

    // ---- catena di coincidenza -----------------------------------------------
    Sync6 u_sync (
        .CLK      (CLK),
        .IN_ASYNC (HIT_ASYNC),
        .OUT_SYNC (hit)
    );

    CoincidenceEngine u_coinc (
        .CLK        (CLK),
        .HIT        (hit),
        .ENABLE     (ENABLE),
        .RESETb     (RESETb),
        .CFG_IDX    (CFG_IDX),
        .TRIG       (TRIG),
        .CFG_ACTIVE (CFG_ACTIVE)
    );

    EdgeDetect u_edge (
        .CLK    (CLK),
        .TRIG   (TRIG),
        .RESETb (RESETb),
        .ENABLE (ENABLE),
        .EVENT  (event_pulse)
    );

    Counter32 u_cnt (
        .CLK    (CLK),
        .RESETb (RESETb),
        //.ENABLE (ENABLE),
        .CLEAR  (clear_counter),
        .EVENT  (event_pulse),
        .COUNT  (count)
    );

    // ---- display dei risultati ------------------------------------------------
    // Durante la fase DISPLAY del controllo ENABLE e' basso e il contatore tiene
    // ancora il valore del ciclo appena concluso (viene azzerato solo alla
    // ripartenza). Indice e conteggio compaiono solo mentre display e' alto,
    // con un clock di ritardo (registri): RESULT_VALID dura DISPLAY_CLK clock.
    always @(posedge CLK) begin
        if (!RESETb || START) begin
            RESULT_VALID <= 1'b0;
            RESULT       <= 32'd0;
            RESULT_INDEX <= 32'd0;
        end else begin
            RESULT_VALID <= display;
            RESULT       <= display ? count       : 32'd0;
            RESULT_INDEX <= display ? cycle_index : 32'd0;
        end
    end

endmodule

// ----------------------------------------------------------------------------
// 4) Controllo acquisizione: N finestre da DT cicli
//    - start: avvia (ignorato se gia’ in corso). dt_cycles e n_cycles vengono
//      copiati allo start, quindi cambiarli durante l’acquisizione non ha effetto.
//    - n_cycles = 0: finestre senza fine, fino a stop.
//    - stop: termina alla fine della finestra in corso (che viene comunque
//      inviata).
//    - out_valid: impulso di 1 ciclo a fine di ogni finestra, con
//      out_count = conteggi della finestra e out_index = numero finestra (da 0).
//    - Il passaggio tra una finestra e la successiva non perde nessun ciclo e
//      nessun EVENT.
// ----------------------------------------------------------------------------
//module acq_ctrl (
//    input  wire        CLK,
//    input  wire        EVENT,
//    input  wire        start,
//    input  wire        stop,
//    input  wire [31:0] dt_cycles,   // durata finestra, in cicli di CLK (>=1)
//    input  wire [31:0] n_cycles,    // numero finestre (0 = fino a stop)
//    output reg         busy,
//    output reg         done,        // impulso di 1 ciclo a fine acquisizione
//    output reg         out_valid,
//    output reg  [31:0] out_count,
//    output reg  [31:0] out_index
//);
//    reg [31:0] dt_r, n_r;
//    reg [31:0] timer, cnt, idx;
//    reg        stop_r;
//
//    initial begin
//        busy = 1'b0; done = 1'b0; out_valid = 1'b0;
//        out_count = 32'd0; out_index = 32'd0;
//        dt_r = 32'd1; n_r = 32'd0;
//        timer = 32'd0; cnt = 32'd0; idx = 32'd0; stop_r = 1'b0;
//    end
//
//    wire [31:0] cnt_now = cnt + {31'd0, EVENT};   // include l’EVENT di questo ciclo
//    wire        fine_fin = (timer + 32'd1 >= dt_r); // ultimo ciclo della finestra
//    wire [31:0] idx_next = idx + 32'd1;
//
//    always @(posedge CLK) begin
//        out_valid <= 1'b0;
//        done      <= 1'b0;
//
//        if (!busy) begin
//            if (start) begin
//                busy   <= 1'b1;
//                dt_r   <= (dt_cycles == 32'd0) ? 32'd1 : dt_cycles;
//                n_r    <= n_cycles;
//                timer  <= 32'd0;
//                cnt    <= 32'd0;
//                idx    <= 32'd0;
//                stop_r <= 1'b0;
//            end
//        end else begin
//            if (stop) stop_r <= 1'b1;
//
//            if (fine_fin) begin
//                // chiude la finestra e apre subito la successiva
//                out_valid <= 1'b1;
//                out_count <= cnt_now;
//                out_index <= idx;
//                timer     <= 32'd0;
//                cnt       <= 32'd0;
//                idx       <= idx_next;
//                if ((n_r != 32'd0 && idx_next >= n_r) || stop_r || stop) begin
//                    busy <= 1'b0;
//                    done <= 1'b1;
//                end
//            end else begin
//                timer <= timer + 32'd1;
//                cnt   <= cnt_now;
//            end
//        end
//    end
//endmodule
//
//
//// ----------------------------------------------------------------------------
//// 5) FIFO per i risultati (lettura da remoto, first-word-fall-through)
////    Scrive {indice, conteggio} (64 bit). dout e’ sempre la parola in testa:
////    leggi dout quando empty=0, poi dai un impulso a rd_en per passare alla
////    successiva. Se si riempie, le nuove parole vengono scartate e overflow
////    resta a 1 fino a un nuovo start (clr).
//// ----------------------------------------------------------------------------
//module res_fifo #(parameter AW = 8) (
//    input  wire        CLK,
//    input  wire        clr,
//    input  wire        wr_en,
//    input  wire [63:0] din,
//    input  wire        rd_en,
//    output wire [63:0] dout,
//    output wire        empty,
//    output reg         overflow
//);
//    reg [63:0]   mem [0:(1<<AW)-1];
//    reg [AW:0]   wp = 0, rp = 0;
//
//    assign empty = (wp == rp);
//    wire   full  = (wp - rp) == (1 << AW);
//    assign dout  = mem[rp[AW-1:0]];
//
//    initial overflow = 1'b0;
//
//    always @(posedge CLK) begin
//        if (clr) begin
//            wp <= 0; rp <= 0; overflow <= 1'b0;
//        end else begin
//            if (wr_en) begin
//                if (full) overflow <= 1'b1;
//                else begin
//                    mem[wp[AW-1:0]] <= din;
//                    wp <= wp + 1'b1;
//                end
//            end
//            if (rd_en && !empty) rp <= rp + 1'b1;
//        end
//    end
//endmodule
//
//
//// ----------------------------------------------------------------------------
//// 6) Top
////    Scrittura da remoto: CFG_IDX + cfg_we, dt_cycles, n_cycles, start, stop
////    Lettura da remoto:   CFG_ACTIVE, busy, done, fifo_dout/fifo_empty/fifo_rd_en,
////                         fifo_overflow
//// ----------------------------------------------------------------------------
//module coincidenze_top (
//    input  wire        CLK,
//    input  wire [5:0]  HIT_async,      // uscite dei discriminatori
//
//    // configurazione logica
//    input  wire        cfg_we,
//    input  wire [6:0]  CFG_IDX,
//    output wire [6:0]  CFG_ACTIVE,
//
//    // parametri acquisizione
//    input  wire [31:0] dt_cycles,      // durata finestra in cicli di CLK
//    input  wire [31:0] n_cycles,       // numero finestre (0 = fino a stop)
//    input  wire        start,
//    input  wire        stop,
//    output wire        busy,
//    output wire        done,
//
//    // risultati
//    input  wire        fifo_rd_en,
//    output wire [63:0] fifo_dout,      // {indice[31:0], conteggio[31:0]}
//    output wire        fifo_empty,
//    output wire        fifo_overflow,
//
//    // utili per debug/ILA
//    output wire        TRIG,
//    output wire        EVENT
//);
//    wire [5:0]  HIT;
//    wire        out_valid;
//    wire [31:0] out_count, out_index;
//
//    Sync6 u_sync (.CLK(CLK), .IN_ASYNC(HIT_async), .OUT_SYNC(HIT));
//
//    CoincidenceEngine u_coinc (
//        .CLK(CLK), .HIT(HIT), .cfg_we(cfg_we), .CFG_IDX(CFG_IDX),
//        .TRIG(TRIG), .CFG_ACTIVE(CFG_ACTIVE)
//    );
//
//    EdgeDetect u_edge (.CLK(CLK), .TRIG(TRIG), .EVENT(EVENT));
//
//    acq_ctrl u_acq (
//        .CLK(CLK), .EVENT(EVENT), .start(start), .stop(stop),
//        .dt_cycles(dt_cycles), .n_cycles(n_cycles),
//        .busy(busy), .done(done),
//        .out_valid(out_valid), .out_count(out_count), .out_index(out_index)
//    );
//
//    res_fifo u_fifo (
//        .CLK(CLK), .clr(start & ~busy),
//        .wr_en(out_valid), .din({out_index, out_count}),
//        .rd_en(fifo_rd_en), .dout(fifo_dout),
//        .empty(fifo_empty), .overflow(fifo_overflow)
//    );
//endmodule