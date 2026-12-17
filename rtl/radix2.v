// ============================================================================
// radix2 -- radix-2 SDF butterfly, purely combinational
//
//   state 00 : fill     -> delay = din_b, op = 0,            outvalid = 0
//   state 01 : butterfly-> op = a + b, delay = a - b,        outvalid = 1
//   state 10 : twiddle  -> op = a * w,  delay = din_b,       outvalid = 1
//   state 11 : idle     -> delay = din_b, op = 0,            outvalid = 0
//
// Twiddles are Q.8 (256 = 1.0) and never exceed +/-256, so the w ports are
// 11-bit signed. The complex multiply uses the 3-multiplier form:
//     re = c(a-b) + b(c-d)
//     im = d(a+b) + b(c-d)
// with every intermediate given an explicit exact width, so no value is
// truncated before the final [31:8] field select.
//
// Every output is assigned on every path -> no latches.
// ============================================================================
module radix2 (
    input  wire        [1:0]  state,
    input  wire signed [23:0] din_a_r,   // feedback, from the delay line
    input  wire signed [23:0] din_a_i,
    input  wire signed [23:0] din_b_r,   // new input, from the previous stage
    input  wire signed [23:0] din_b_i,
    input  wire signed [10:0] w_r,       // twiddle, Q.8
    input  wire signed [10:0] w_i,
    output reg  signed [23:0] op_r,
    output reg  signed [23:0] op_i,
    output reg  signed [23:0] delay_r,
    output reg  signed [23:0] delay_i,
    output reg                outvalid
);

    // ---- butterfly (24-bit wrapping, matching the original behaviour) ----
    wire signed [23:0] bf_sum_r  = din_a_r + din_b_r;
    wire signed [23:0] bf_sum_i  = din_a_i + din_b_i;
    wire signed [23:0] bf_diff_r = din_a_r - din_b_r;
    wire signed [23:0] bf_diff_i = din_a_i - din_b_i;

    // ---- complex multiply, exact widths ----
    wire signed [24:0] a_diff = din_a_r - din_a_i;   // 24 - 24  -> 25, exact
    wire signed [24:0] a_sum  = din_a_r + din_a_i;   // 24 + 24  -> 25, exact
    wire signed [11:0] w_diff = w_r     - w_i;       // 11 - 11  -> 12, exact

    wire signed [35:0] prod_r = w_r * a_diff;        // 11 x 25  -> 36, exact
    wire signed [35:0] prod_i = w_i * a_sum;         // 11 x 25  -> 36, exact
    wire signed [35:0] inter  = din_a_i * w_diff;    // 24 x 12  -> 36, exact

    wire signed [36:0] mul_r  = prod_r + inter;      // 36 + 36  -> 37, exact
    wire signed [36:0] mul_i  = prod_i + inter;

    always @(*) begin
        // defaults cover states 00 and 11
        op_r     = 24'sd0;
        op_i     = 24'sd0;
        delay_r  = din_b_r;
        delay_i  = din_b_i;
        outvalid = 1'b0;

        case (state)
            2'b01: begin
                op_r     = bf_sum_r;
                op_i     = bf_sum_i;
                delay_r  = bf_diff_r;
                delay_i  = bf_diff_i;
                outvalid = 1'b1;
            end
            2'b10: begin
                op_r     = mul_r[31:8];
                op_i     = mul_i[31:8];
                outvalid = 1'b1;
            end
            default: ;
        endcase
    end

endmodule
