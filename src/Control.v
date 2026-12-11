module RunningOneCycleControl #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR_AND_START,         // clear is also the start command
    input  wire [31:0] TIME,          // acquisition time in seconds
    output reg         ENABLE,
    output reg         CLEAR_COUNTER,
    output reg         FINISHED      
);

    localparam [1:0] S_CLEAR = 2'd0,
                     S_RUN   = 2'd1,
                     S_DONE  = 2'd2;

    reg [1:0]  state;
    reg [63:0] max_clock_cycles;
    reg [63:0] this_count;

    always @(posedge CLK) begin
        if (!RESETb || CLEAR_AND_START) begin
            state            <= S_CLEAR;
            CLEAR_COUNTER    <= 1'b1;
            ENABLE           <= 1'b0;
            FINISHED         <= 1'b0;
            this_count       <= 64'd0;
            max_clock_cycles <= 64'd0;
        end else begin
            case (state)
                S_CLEAR: begin
                    // latch the target once, release the counter clear
                    max_clock_cycles <= {32'b0, TIME} * CLK_FREQ_HZ;
                    CLEAR_COUNTER    <= 1'b0;
                    ENABLE           <= 1'b1;
                    state            <= S_RUN;
                end

                S_RUN: begin
                    this_count <= this_count + 64'd1;
                    if (this_count + 64'd1 >= max_clock_cycles) begin
                        ENABLE   <= 1'b0;
                        FINISHED <= 1'b1;
                        state    <= S_DONE;
                    end
                end

                S_DONE: begin
                    // hold FINISHED until CLEAR / RESETb restarts the cycle
                    ENABLE   <= 1'b0;
                    FINISHED <= 1'b1;
                end

                default: state <= S_CLEAR;
            endcase
        end
    end

endmodule


module RunningMultiCycleControl #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR_AND_START, // clear is also the start command
    input  wire [31:0] TIME,            // durata di ogni ciclo, in secondi
    input  wire [31:0] N_CYCLES,        // numero di cicli
    output wire        ENABLE,          // da usare per abilitare il contatore
    output wire        CLEAR_COUNTER,   // azzera il contatore a inizio ciclo
    output reg         CYCLE_DONE,      // impulso di 1 clk a fine di ogni ciclo
    output reg  [31:0] CYCLE_INDEX,     // indice (da 0) del ciclo in corso / appena finito
    output reg         FINISHED         // tutti i cicli completati
);

    localparam [2:0] S_START   = 3'd0,
                     S_WAIT    = 3'd1,
                     S_RESTART = 3'd2,
                     S_RELEASE = 3'd3,
                     S_END     = 3'd4,
                     S_HOLD    = 3'd5;

    reg [2:0]  state;
    reg [31:0] n_latched;
    reg        restart_r;
    wire       one_finished;

    RunningOneCycleControl #(.CLK_FREQ_HZ(CLK_FREQ_HZ)) u_one (
        .CLK           (CLK),
        .RESETb        (RESETb),
        .CLEAR         (CLEAR_AND_START | restart_r),
        .TIME          (TIME),
        .ENABLE        (ENABLE),
        .CLEAR_COUNTER (CLEAR_COUNTER),
        .FINISHED      (one_finished)
    );

    always @(posedge CLK) begin
        if (!RESETb || CLEAR_AND_START) begin
            state       <= S_START;
            restart_r   <= 1'b0;
            CYCLE_DONE  <= 1'b0;
            CYCLE_INDEX <= 32'd0;
            FINISHED    <= 1'b0;
            n_latched   <= 32'd0;
        end else begin
            case (state)
                S_START: begin
                    n_latched <= N_CYCLES;       // latch una volta sola
                    state     <= S_WAIT;
                end

                S_WAIT: begin
                    if (one_finished) begin
                        CYCLE_DONE <= 1'b1;      // il contatore tiene ancora il valore
                        if (CYCLE_INDEX + 32'd1 >= n_latched)
                            state <= S_END;
                        else
                            state <= S_RESTART;
                    end
                end

                S_RESTART: begin                 // CYCLE_DONE e' stato campionato
                    CYCLE_DONE  <= 1'b0;
                    CYCLE_INDEX <= CYCLE_INDEX + 32'd1;
                    restart_r   <= 1'b1;         // fa ripartire il modulo interno
                    state       <= S_RELEASE;
                end

                S_RELEASE: begin                 // aspetta che FINISHED interno cali
                    restart_r <= 1'b0;
                    state     <= S_WAIT;
                end

                S_END: begin
                    CYCLE_DONE <= 1'b0;
                    FINISHED   <= 1'b1;
                    state      <= S_HOLD;
                end

                S_HOLD: begin
                    FINISHED <= 1'b1;            // fino a CLEAR / RESETb
                end

                default: state <= S_START;
            endcase
        end
    end

endmodule
