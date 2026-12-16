

module SelectorLongpress #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000,    
    parameter [31:0] DEBOUNCE_MS = 32'd20,
    parameter [31:0] LONG_MS     = 32'd2000
)(
    input  wire CLK,
    input  wire BTN_RAW,      // active-high here; invert active-low KEYs outside
    output reg  SHORT_PULSE,  // 1 CLK pulse on release if held < LONG_MS
    output reg  LONG_PULSE    // 1 CLK pulse when LONG_MS is reached
);

    localparam [31:0] DEB_CYCLES  = (CLK_FREQ_HZ / 1000) * DEBOUNCE_MS;
    localparam [31:0] LONG_CYCLES = (CLK_FREQ_HZ / 1000) * LONG_MS;

    reg [1:0]  sync       = 2'b00;
    reg [31:0] deb_cnt    = 32'd0;
    reg        btn_clean  = 1'b0;
    reg        btn_prev   = 1'b0;
    reg [31:0] hold_cnt   = 32'd0;
    reg        long_fired = 1'b0;

    initial begin
        SHORT_PULSE = 1'b0;
        LONG_PULSE  = 1'b0;
    end

    always @(posedge CLK) begin
        SHORT_PULSE <= 1'b0;
        LONG_PULSE  <= 1'b0;

        // 1) synchronizer
        sync <= {sync[0], BTN_RAW};

        // 2) debounce
        if (sync[1] == btn_clean) begin
            deb_cnt <= 32'd0;
        end else if (deb_cnt == DEB_CYCLES) begin
            btn_clean <= sync[1];
            deb_cnt   <= 32'd0;
        end else begin
            deb_cnt <= deb_cnt + 32'd1;
        end

        // 3) press timing
        btn_prev <= btn_clean;

        if (btn_clean) begin
            if (hold_cnt < LONG_CYCLES) begin
                hold_cnt <= hold_cnt + 32'd1;
            end else if (!long_fired) begin
                LONG_PULSE <= 1'b1;      // fires once, while still held
                long_fired <= 1'b1;
            end
        end else begin
            if (btn_prev && !long_fired)
                SHORT_PULSE <= 1'b1;     // released before threshold
            hold_cnt   <= 32'd0;
            long_fired <= 1'b0;
        end
    end

endmodule

module ResetGenerator #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000,    
    parameter [31:0] STRETCH_US  = 32'd1000          // how long RESETb stays low
)(
    input  wire CLK,
    input  wire LONG_PULSE,   // from button_longpress
    output reg  RESETb          // active-low global reset, registered
);

    localparam [31:0] STRETCH_CYCLES = (CLK_FREQ_HZ / 1_000_000) * STRETCH_US;

    // Starts non-zero so the design is also held in reset after power-up/configuration
    reg [31:0] cnt = STRETCH_CYCLES;

    initial RESETb = 1'b0;

    always @(posedge CLK) begin
        if (LONG_PULSE)
            cnt <= STRETCH_CYCLES;       // (re)start the reset window
        else if (cnt != 32'd0)
            cnt <= cnt - 32'd1;

        // Low while the window is active, released synchronously
        RESETb <= (cnt == 32'd0) && !LONG_PULSE;
    end

endmodule

module ResetSyncronizer (
    input  wire CLK,
    input  wire RESETb_IN,
    output wire RESETb_OUT
);
    reg [1:0] ff = 2'b00;

    always @(posedge CLK or negedge RESETb_IN) begin
        if (!RESETb_IN) ff <= 2'b00;
        else          ff <= {ff[0], 1'b1};
    end

    assign RESETb_OUT = ff[1];
endmodule

module LocalConfiguration #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000
) (
    // inputs
    input wire        CLK,
    input wire        IS_LOCAL, 
    // In the "upstream module", for example TIME <= is_local ? LOCAL_TIME : REMOTE_TIME;
    input wire        RESETb, // .RESETb(ResetSyncronizer.RESETb_OUT)
    input wire        START,  // .START(SelectorLongpress.SHORT_PULSE)
    input wire        CYCLE_DONE,
    input wire        ACQUISITION_DONE, 
    input wire [31:0] RE_CONTROL,
    // outputs 
    // * telescope
    output wire       START,
    // * display
    output reg [6:0]  CFG_IDX,
    output reg [2:0]  N_INPUTS,
    output reg [31:0] TIME, // 1s base
    output reg [31:0] CURRENT_TIME, // 1s base
    output reg [31:0] N_CYCLES,
    output reg [31:0] CYCLE_INDEX,
    output reg [31:0] COUNT,
    output reg        IS_RUNNING
);

    localparam [2:0] S_INIT             = 3'd0,
                     S_LOGIC_SELECTOR   = 3'd1,
                     S_NINPUTS_SELECTOR = 3'd2,
                     S_TIME_SELECTOR    = 3'd3,
                     S_NCYCLES_SELECTOR = 3'd4,
                     S_ISSUE_START      = 3'd5,
                     S_WAIT             = 3'd6,
                     S_SENDOUT          = 3'd7;

    reg [2:0] state;

    always @(posedge CLK) begin
        if (!RESETb || IS_LOCAL) begin
            state        <= S_INIT;
            CFG_IDX      <= 7'd0;
            N_INPUTS     <= 3'b0;
            TIME         <= 32'b0;
            CURRENT_TIME <= 32'b0;
            N_CYCLES     <= 32'd0;
            CYCLE_INDEX  <= 32'b0;
            COUNT        <= 32'd0;
            IS_RUNNING   <= 1'd0;
        end
        else begin
        
        // Here put the state machine

        end
    end

endmodule