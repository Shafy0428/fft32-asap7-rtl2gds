// ============================================================================
// shift_16 -- SDF feedback delay line, depth 16 x 24 bit (real and imaginary)
//
// Begins shifting on the first in_valid and keeps shifting from then on.
// Fix: the original carried an unused counter_16, which synthesis deleted and
// LEC then reported as unmapped points. Removed.
// ============================================================================
module shift_16 (
    input  wire               clk,
    input  wire               reset,
    input  wire               in_valid,
    input  wire signed [23:0] din_r,
    input  wire signed [23:0] din_i,
    output wire signed [23:0] dout_r,
    output wire signed [23:0] dout_i
);

    reg [383:0] shift_reg_r;
    reg [383:0] shift_reg_i;
    reg              valid;

    assign dout_r = shift_reg_r[383:360];
    assign dout_i = shift_reg_i[383:360];

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            shift_reg_r <= {384{1'b0}};
            shift_reg_i <= {384{1'b0}};
            valid       <= 1'b0;
        end else if (in_valid || valid) begin
            shift_reg_r <= {shift_reg_r[359:0], din_r};
            shift_reg_i <= {shift_reg_i[359:0], din_i};
            valid       <= 1'b1;
        end
    end

endmodule
