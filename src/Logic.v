// ----------------------------------------------------------------------------
// Syncronize the 6 bit input to the CLK (posedge)
// This way the hits (which are 6 bit inputs) are not asynchronous but synced
// ----------------------------------------------------------------------------
module Sync6 (
    input  wire       CLK,
    input  wire [5:0] IN_ASYNC,
    output reg  [5:0] OUT_SYNC
);
    reg [5:0] s1;
    always @(posedge CLK) begin
        s1       <= IN_ASYNC;
        OUT_SYNC <= s1;
    end
endmodule

// ----------------------------------------------------------------------------
// 2) Coincidenza programmabile: numero di config -> tabella 64 bit -> TRIGger
// ----------------------------------------------------------------------------

//           _   _   _   _   _   _   _   _   _   _   _   _   _   _   _
// CLK     _| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| |_| 


module CoincidenceEngine (
    input  wire       CLK,
    input  wire [5:0] HIT,          // Sync'ed scintillation bars
    input  wire       ENABLE,       // Enable gate
    input  wire       RESETb,       // Reset (low)
    input  wire [6:0] CFG_IDX,      // numero configurazione 1..107
    output reg        TRIG,         // 1 finche’ la logica scelta e’ soddisfatta
    output reg  [6:0] CFG_ACTIVE    // config attiva (0 = nessuna)
);
    reg [63:0] rom [0:106];        // riga 0 = config 1, ..., riga 106 = config 107
    initial $readmemh("catalogo.mem", rom);

    initial CFG_ACTIVE = 7'd0;
    initial TRIG       = 1'b0;

    always @(posedge CLK) begin
        if (RESETb == 0) begin
            CFG_ACTIVE = 7'd0;
            TRIG       = 1'b0;
        end
        else begin
        if (ENABLE)
            CFG_ACTIVE <= (CFG_IDX >= 7'd1 && CFG_IDX <= 7'd107) ? CFG_IDX : 7'd0;
        TRIG <= (CFG_ACTIVE == 7'd0) ? 1'b0 : rom[CFG_ACTIVE - 7'd1][HIT];
        end
    end
endmodule

// ----------------------------------------------------------------------------
// 3) Fronte di salita: impulso di 1 ciclo per ogni passaggio 0->1 di TRIG
//    (nessun tempo morto)
// ----------------------------------------------------------------------------
module EdgeDetect (
    input  wire CLK,
    input  wire TRIG,
    input  wire RESETb, // Reset (low)
    input  wire ENABLE, // Enable gate (runing mode 1, all other modes 0)
    output reg  EVENT,
);
    reg TRIG_d;
    initial begin
        TRIG_d = 1'b0;
        EVENT = 1'b0;
    end
    always @(posedge CLK) begin
        if (RESETb) begin
            TRIG_d = 1'b0;
            EVENT = 1'b0;
        end 
        else begin
            if (ENABLE) begin
                TRIG_d <= TRIG;
                EVENT <= TRIG & ~TRIG_d;
            end
        end
    end
endmodule

module Counter32 (
    input wire        CLK,
    input wire        RESETb,
    input wire        ENABLE,
    input wire        CLEAR,
    input wire        EVENT,
    output reg [31:0] COUNT
);

    always @(posedge) begin    
        if (RESETb == 0)
            COUNT <= 32'b0;
        else begin
            if (CLEAR == 1'b1 || ~ENABLE)
                COUNT <= 0;
            else begin
                COUNT <= COUNT + {31'b0, EVENT};
            end
        end
    end

endmodule

module RunningControl (
    input wire CLK,
    input wire RESETb,
    input wire ENABLE,
    // input wire START,
    // input wire STOP,
);

    // TODO
    
endmodule