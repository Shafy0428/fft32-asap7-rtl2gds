// ============================================================================
// ROM_2 -- stage-4 controller + twiddle ROM, W4^k in Q.8
// Waits for 2 valid inputs, then alternates 2 cycles state 1 / 2 cycles state 2.
// Fix: undriven 'valid' removed; counter saturates.
// ============================================================================
module ROM_2 (
    input  wire               clk,
    input  wire               in_valid,
    input  wire               reset,
    output reg  signed [10:0] w_r,
    output reg  signed [10:0] w_i,
    output reg         [1:0]  state
);

    reg  [1:0] count;                        // 0..2, saturating
    reg  [1:0] s_count;                      // 0..3
    wire       started = (count == 2'd2);

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            count   <= 2'd0;
            s_count <= 2'd0;
        end else begin
            if (in_valid && !started) count   <= count + 2'd1;
            if (started)              s_count <= s_count + 2'd1;
        end
    end

    always @(*) begin
        if      (!started)   state = 2'd0;
        else if (s_count[1]) state = 2'd2;   // s_count 2..3
        else                 state = 2'd1;   // s_count 0..1

        if (s_count == 2'd3) begin
            w_r =  11'sd0;   w_i = -11'sd256;    // -j
        end else begin
            w_r =  11'sd256; w_i =  11'sd0;      //  1
        end
    end

endmodule
