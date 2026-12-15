// 
// Run control modules 
// Authors: F Polleri <fpolleri@ge.infn.it>, M Sotgia <msotgia@ge.infn.it>
// Date: Dec 11, 2026
//


// ooooOOOoooOOOoooOOOoooOOOoooo
// # `module` RunningOneCycleControl 
// ## parameter(s)
// - CLK_FREQ_HZ: set the clock frequency, used to convert time 
//                units in clock units (default is 31.25 MHz)
// ## ports
// - CLK: clock signal
// - RESETb: low-reset wire (0 is reset)
// - CLEAR_AND_START: issues either a clear or a start of the cycle sequence
// - TIME: time of the cylce passed in units of seconds
// - ENABLE: enable the acquisition (therefore disables any change 
//           of the configuration)
// - CLEAR_COUNTER: output to be sent to the counter, controls whether the 
//                  counter should be cleared
// - FINISHED: issues a "cycle finished" 1 signal
// ooooOOOoooOOOoooOOOoooOOOoooo
module RunningOneCycleControl #(
    parameter [63:0] CLK_FREQ_HZ = 64'd1000
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR,         // clear is also the start command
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
        if (!RESETb || CLEAR) begin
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

// ooooOOOoooOOOoooOOOoooOOOoooo
// # `module` RunningMultiCycleControl 
// ## parameter(s)
// - CLK_FREQ_HZ: set the clock frequency, used to convert time 
//                units in clock units (default is 31.25 MHz)
// - PRE_SLEEP: clocks before the results are displayed
// - DISPLAY_CLK: clocks over which the count is displayed
// - POST_SLEEP_CLK: clocks after the results are displayed
// ## ports
// - CLK
// - RESETb
// - CLEAR: clear is also the start command
// - TIME: duration (in seconds) of each acquisition cycle
// - N_CYCLES: number of acquisition cycles (0 is treated like 1)
// - ENABLE: enable the modules that take the hits, sync 'em and count the coincidences
// - CLEAR_COUNTER: zeroes the counter at the beginning of each cycle 
// - CYCLE_DONE: 1 clock pulse, tells the DAQ the cycle has finished
// - DISPLAY: this is kept high for DISPLAY_CLK clk: during this phase
//            the display shows the results
// - CYCLE_INDEX: index (starting from zero) of te current (or just finished) cylce
// - FINISHED: signal that all cycles have finished
//
// ooooOOOoooOOOoooOOOoooOOOoooo
// This modules controls the acquisition of N cycles like
//
//   [cylce: ENABLE alto] -> sleep -> [display results] -> sleep -> [next cycle]
//                         PRE_SLEEP    DISPLAY_CLK    POST_SLEEP_CLK
//
// During the "sleep" and "display" phases, ENABLE is low and the counter (implemented
//  outside this module) keeps the count of this cycle. after the second "sleep" 
// phase, the counter is cleared by the issuing of the CLEAR_COUNTER signal.
//
// In the module the time durations are converted in clock counts. 0 is ALWAYS 
// threated like 1. Between the end of one cycle and the start of the second, 
// ENABLE is lowered for PRE_SLEEP_CLK + DISPLAY_CLK + POST_SLEEP_CLK + 5 clock.
// ooooOOOoooOOOoooOOOoooOOOoooo

module RunningMultiCycleControl #(
    parameter [63:0] CLK_FREQ_HZ    = 64'd31_250_000,
    parameter [31:0] PRE_SLEEP_CLK  = 32'd8,    // fine ciclo  -> display
    parameter [31:0] DISPLAY_CLK    = 32'd8,    // durata del display dei risultati
    parameter [31:0] POST_SLEEP_CLK = 32'd8     // display     -> inizio ciclo dopo
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR,
    input  wire [31:0] TIME,
    input  wire [31:0] N_CYCLES,
    output wire        ENABLE,
    output wire        CLEAR_COUNTER,
    output reg         CYCLE_DONE,
    output reg         DISPLAY,
    output reg  [31:0] CYCLE_INDEX,
    output reg         FINISHED
);

    localparam [3:0] S_START   = 4'd0,
                     S_WAIT    = 4'd1,
                     S_PRE     = 4'd2,
                     S_SHOW    = 4'd3,
                     S_POST    = 4'd4,
                     S_RESTART = 4'd5,
                     S_RELEASE = 4'd6,
                     S_END     = 4'd7,
                     S_HOLD    = 4'd8;

    reg [3:0]  state;
    reg [31:0] n_latched;
    reg [31:0] tmr;
    reg        restart_r;
    wire       one_finished;

    RunningOneCycleControl #(.CLK_FREQ_HZ(CLK_FREQ_HZ)) u_one (
        .CLK           (CLK),
        .RESETb        (RESETb),
        .CLEAR         (CLEAR | restart_r),
        .TIME          (TIME),
        .ENABLE        (ENABLE),
        .CLEAR_COUNTER (CLEAR_COUNTER),
        .FINISHED      (one_finished)
    );

    always @(posedge CLK) begin
        if (!RESETb || CLEAR) begin
            state       <= S_START;
            restart_r   <= 1'b0;
            CYCLE_DONE  <= 1'b0;
            DISPLAY     <= 1'b0;
            CYCLE_INDEX <= 32'd0;
            FINISHED    <= 1'b0;
            n_latched   <= 32'd0;
            tmr         <= 32'd0;
        end else begin
            case (state)
                S_START: begin
                    n_latched <= N_CYCLES; // Latches once
                    state     <= S_WAIT;
                end

                S_WAIT: begin // Waiting for one cycle to end...
                    if (one_finished) begin
                        CYCLE_DONE <= 1'b1;
                        tmr        <= 32'd0;
                        state      <= S_PRE;
                    end
                end

                S_PRE: begin // End of one cycle, going to the next
                    CYCLE_DONE <= 1'b0;
                    if (tmr + 32'd1 >= PRE_SLEEP_CLK) begin
                        tmr     <= 32'd0;
                        DISPLAY <= 1'b1;
                        state   <= S_SHOW;
                    end else begin
                        tmr <= tmr + 32'd1;
                    end
                end

                S_SHOW: begin // Display gets updated with latest results 
                    if (tmr + 32'd1 >= DISPLAY_CLK) begin
                        tmr     <= 32'd0;
                        DISPLAY <= 1'b0;
                        state   <= S_POST;
                    end else begin
                        tmr <= tmr + 32'd1;
                    end
                end

                S_POST: begin // Switching from Display to new acquisition
                    if (tmr + 32'd1 >= POST_SLEEP_CLK) begin
                        tmr   <= 32'd0;
                        state <= (CYCLE_INDEX + 32'd1 >= n_latched) ? S_END : S_RESTART;
                    end else begin
                        tmr <= tmr + 32'd1;
                    end
                end

                S_RESTART: begin
                    CYCLE_INDEX <= CYCLE_INDEX + 32'd1;
                    restart_r   <= 1'b1; // Restart (clean) the one cycle module
                    state       <= S_RELEASE;
                end

                S_RELEASE: begin // Waits for the FINISHED signal on the internal modules
                    restart_r <= 1'b0;
                    state     <= S_WAIT;
                end

                S_END: begin
                    FINISHED <= 1'b1;
                    state    <= S_HOLD;
                end

                S_HOLD: begin
                    FINISHED <= 1'b1; // Until CLEAR / RESETb
                end

                default: state <= S_START;
            endcase
        end
    end

endmodule