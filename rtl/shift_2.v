// ============================================================================
// shift_2 -- SDF feedback delay line, depth 2 x 24 bit (real and imaginary)
//
// Begins shifting on the first in_valid and keeps shifting from then on.
// Fix: the original carried an unused counter_2, which synthesis deleted and
// LEC then reported as unmapped points. Removed.
// ============================================================================
module shift_2 (
    input  wire               clk,
    input  wire               reset,
    input  wire               in_valid,
    input  wire signed [23:0] din_r,
    input  wire signed [23:0] din_i,
    output wire signed [23:0] dout_r,
    output wire signed [23:0] dout_i
);

    reg [47:0] shift_reg_r;
    reg [47:0] shift_reg_i;
    reg              valid;

    assign dout_r = shift_reg_r[47:24];
    assign dout_i = shift_reg_i[47:24];

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            shift_reg_r <= {48{1'b0}};
            shift_reg_i <= {48{1'b0}};
            valid       <= 1'b0;
        end else if (in_valid || valid) begin
            shift_reg_r <= {shift_reg_r[23:0], din_r};
            shift_reg_i <= {shift_reg_i[23:0], din_i};
            valid       <= 1'b1;
        end
    end

endmodule
