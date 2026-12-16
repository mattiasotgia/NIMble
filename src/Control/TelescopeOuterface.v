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

    // pass-through 
    output wire        CYCLE_DONE,
    output wire        FINISHED,        // tutti i cicli completati

    // utili per debug / ILA
    output wire        ENABLE,
    output wire        TRIG
);

    wire        clear_counter;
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
        .CYCLE_DONE    (CYCLE_DONE),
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
            RESULT <= count // <= display ? count : 32'd0; 
            RESULT_INDEX <= display ? cycle_index : 32'd0;
        end
    end

endmodule
