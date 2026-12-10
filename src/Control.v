

module RunningOneCycleControl #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR,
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


module RunningAllCyclesControl #(
    parameter [63:0] CLK_FREQ_HZ = 64'd31_250_000
)(
    input  wire        CLK,
    input  wire        RESETb,
    input  wire        CLEAR,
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

// module RunningControl (
//     input wire CLK,
//     input wire RESETb, // this is to be issued at start...
//     input wire START,
//     input wire [31:0] CYCLES,
//     input wire FINISHED_ONECYCLE,
//     output reg [31:0] CYCLE_ID,
//     output FINISHED,
//     output CLEAR_ONECYCLE
// );

//     reg [31:0] this_cycle;


//     always @(posedge CLK) begin
//         if (RESETb == 0) begin
//             this_cycle <= 0;
//             FINISHED <= 0;
//             CLEAR_ONECYCLE <= 0;
//             CYCLE_ID <= 0;
//         end
//         else begin
            
//         end

//     end
    
// endmodule