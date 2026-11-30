// ============================================================================
// Sistema di coincidenza a 6 barrette scintillatrici, con acquisizione a finestre
// Configurazione scelta da remoto con un numero 1..107 (vedi catalogo.txt)
// Lettere: A=HIT[0], B=HIT[1], C=HIT[2], D=HIT[3], E=HIT[4], F=HIT[5]
// Richiede catalogo.mem nel progetto (107 righe da 64 bit in esadecimale)
// Si assume che i discriminatori diano 1 = barra colpita
//
// Acquisizione: N finestre consecutive, ciascuna di DT cicli di clock.
// A fine finestra il numero di conteggi viene scritto in una FIFO (lettura da
// remoto) e parte subito la finestra successiva, senza perdere cicli.
// ============================================================================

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
module acq_ctrl (
    input  wire        CLK,
    input  wire        EVENT,
    input  wire        start,
    input  wire        stop,
    input  wire [31:0] dt_cycles,   // durata finestra, in cicli di CLK (>=1)
    input  wire [31:0] n_cycles,    // numero finestre (0 = fino a stop)
    output reg         busy,
    output reg         done,        // impulso di 1 ciclo a fine acquisizione
    output reg         out_valid,
    output reg  [31:0] out_count,
    output reg  [31:0] out_index
);
    reg [31:0] dt_r, n_r;
    reg [31:0] timer, cnt, idx;
    reg        stop_r;

    initial begin
        busy = 1'b0; done = 1'b0; out_valid = 1'b0;
        out_count = 32'd0; out_index = 32'd0;
        dt_r = 32'd1; n_r = 32'd0;
        timer = 32'd0; cnt = 32'd0; idx = 32'd0; stop_r = 1'b0;
    end

    wire [31:0] cnt_now = cnt + {31'd0, EVENT};   // include l’EVENT di questo ciclo
    wire        fine_fin = (timer + 32'd1 >= dt_r); // ultimo ciclo della finestra
    wire [31:0] idx_next = idx + 32'd1;

    always @(posedge CLK) begin
        out_valid <= 1'b0;
        done      <= 1'b0;

        if (!busy) begin
            if (start) begin
                busy   <= 1'b1;
                dt_r   <= (dt_cycles == 32'd0) ? 32'd1 : dt_cycles;
                n_r    <= n_cycles;
                timer  <= 32'd0;
                cnt    <= 32'd0;
                idx    <= 32'd0;
                stop_r <= 1'b0;
            end
        end else begin
            if (stop) stop_r <= 1'b1;

            if (fine_fin) begin
                // chiude la finestra e apre subito la successiva
                out_valid <= 1'b1;
                out_count <= cnt_now;
                out_index <= idx;
                timer     <= 32'd0;
                cnt       <= 32'd0;
                idx       <= idx_next;
                if ((n_r != 32'd0 && idx_next >= n_r) || stop_r || stop) begin
                    busy <= 1'b0;
                    done <= 1'b1;
                end
            end else begin
                timer <= timer + 32'd1;
                cnt   <= cnt_now;
            end
        end
    end
endmodule


// ----------------------------------------------------------------------------
// 5) FIFO per i risultati (lettura da remoto, first-word-fall-through)
//    Scrive {indice, conteggio} (64 bit). dout e’ sempre la parola in testa:
//    leggi dout quando empty=0, poi dai un impulso a rd_en per passare alla
//    successiva. Se si riempie, le nuove parole vengono scartate e overflow
//    resta a 1 fino a un nuovo start (clr).
// ----------------------------------------------------------------------------
module res_fifo #(parameter AW = 8) (
    input  wire        CLK,
    input  wire        clr,
    input  wire        wr_en,
    input  wire [63:0] din,
    input  wire        rd_en,
    output wire [63:0] dout,
    output wire        empty,
    output reg         overflow
);
    reg [63:0]   mem [0:(1<<AW)-1];
    reg [AW:0]   wp = 0, rp = 0;

    assign empty = (wp == rp);
    wire   full  = (wp - rp) == (1 << AW);
    assign dout  = mem[rp[AW-1:0]];

    initial overflow = 1'b0;

    always @(posedge CLK) begin
        if (clr) begin
            wp <= 0; rp <= 0; overflow <= 1'b0;
        end else begin
            if (wr_en) begin
                if (full) overflow <= 1'b1;
                else begin
                    mem[wp[AW-1:0]] <= din;
                    wp <= wp + 1'b1;
                end
            end
            if (rd_en && !empty) rp <= rp + 1'b1;
        end
    end
endmodule


// ----------------------------------------------------------------------------
// 6) Top
//    Scrittura da remoto: CFG_IDX + cfg_we, dt_cycles, n_cycles, start, stop
//    Lettura da remoto:   CFG_ACTIVE, busy, done, fifo_dout/fifo_empty/fifo_rd_en,
//                         fifo_overflow
// ----------------------------------------------------------------------------
module coincidenze_top (
    input  wire        CLK,
    input  wire [5:0]  HIT_async,      // uscite dei discriminatori

    // configurazione logica
    input  wire        cfg_we,
    input  wire [6:0]  CFG_IDX,
    output wire [6:0]  CFG_ACTIVE,

    // parametri acquisizione
    input  wire [31:0] dt_cycles,      // durata finestra in cicli di CLK
    input  wire [31:0] n_cycles,       // numero finestre (0 = fino a stop)
    input  wire        start,
    input  wire        stop,
    output wire        busy,
    output wire        done,

    // risultati
    input  wire        fifo_rd_en,
    output wire [63:0] fifo_dout,      // {indice[31:0], conteggio[31:0]}
    output wire        fifo_empty,
    output wire        fifo_overflow,

    // utili per debug/ILA
    output wire        TRIG,
    output wire        EVENT
);
    wire [5:0]  HIT;
    wire        out_valid;
    wire [31:0] out_count, out_index;

    Sync6 u_sync (.CLK(CLK), .IN_ASYNC(HIT_async), .OUT_SYNC(HIT));

    CoincidenceEngine u_coinc (
        .CLK(CLK), .HIT(HIT), .cfg_we(cfg_we), .CFG_IDX(CFG_IDX),
        .TRIG(TRIG), .CFG_ACTIVE(CFG_ACTIVE)
    );

    EdgeDetect u_edge (.CLK(CLK), .TRIG(TRIG), .EVENT(EVENT));

    acq_ctrl u_acq (
        .CLK(CLK), .EVENT(EVENT), .start(start), .stop(stop),
        .dt_cycles(dt_cycles), .n_cycles(n_cycles),
        .busy(busy), .done(done),
        .out_valid(out_valid), .out_count(out_count), .out_index(out_index)
    );

    res_fifo u_fifo (
        .CLK(CLK), .clr(start & ~busy),
        .wr_en(out_valid), .din({out_index, out_count}),
        .rd_en(fifo_rd_en), .dout(fifo_dout),
        .empty(fifo_empty), .overflow(fifo_overflow)
    );
endmodule