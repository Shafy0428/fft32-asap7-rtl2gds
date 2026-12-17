// ============================================================================
// shift_1 -- SDF feedback delay line, depth 1 x 24 bit (real and imaginary)
// Fix: unused counter_1 removed.
// ============================================================================
module shift_1 (
    input  wire               clk,
    input  wire               reset,
    input  wire               in_valid,
    input  wire signed [23:0] din_r,
    input  wire signed [23:0] din_i,
    output reg  signed [23:0] dout_r,
    output reg  signed [23:0] dout_i
);

    reg valid;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            dout_r <= 24'sd0;
            dout_i <= 24'sd0;
            valid  <= 1'b0;
        end else if (in_valid || valid) begin
            dout_r <= din_r;
            dout_i <= din_i;
            valid  <= 1'b1;
        end
    end

endmodule
