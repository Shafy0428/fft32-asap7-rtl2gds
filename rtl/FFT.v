// ============================================================================
// FFT -- 32-point radix-2 SDF (single-path delay feedback) pipelined FFT
//
//   TOP MODULE of this design.
//
//   Input   : 32 samples on 32 consecutive cycles with in_valid high
//             din_r / din_i are 12-bit signed
//   Output  : X[0] .. X[31] in natural order on 32 consecutive cycles with
//             out_valid high; dout_r / dout_i are 16-bit signed
//   Latency : out_valid rises 68 cycles after the first in_valid
//             (65 un-pipelined; +1 per pipeline register, 3 of them)
//   Scope   : one frame per reset (same as the design this is based on)
//
//   Internal format is Q16.8. The output takes bits [23:8] of the final
//   butterfly, so |X[k]| must stay below 32768. With 12-bit inputs that means
//   keeping the input amplitude at or below roughly +/-700 to be safe against
//   the worst-case coherent sum. Full-scale 12-bit inputs can overflow.
//
//   Cleaned for synthesis and LEC:
//     * no `include - the flow reads every .v file explicitly
//     * no undriven nets, no inferred latches
//     * no unused counters (they became unmapped points)
//     * input registers hold only the 12 real bits, so there are no constant
//       or duplicated flops for synthesis to delete
//     * results are written in natural order and streamed out for exactly
//       32 cycles, then out_valid goes low and stays low
// ============================================================================
module FFT (
    input  wire               clk,
    input  wire               reset,       // asynchronous, active high
    input  wire               in_valid,
    input  wire signed [11:0] din_r,
    input  wire signed [11:0] din_i,
    output reg                out_valid,
    output reg  signed [15:0] dout_r,
    output reg  signed [15:0] dout_i
);

    // ------------------------------------------------------------------
    // Input registers. Only the 12 significant bits are stored; the Q16.8
    // extension is combinational so no constant flops are inferred.
    // ------------------------------------------------------------------
    reg signed [11:0] din_r_q, din_i_q;
    reg               in_valid_q;

    wire signed [23:0] din_r_ext = {{4{din_r_q[11]}}, din_r_q, 8'd0};
    wire signed [23:0] din_i_ext = {{4{din_i_q[11]}}, din_i_q, 8'd0};

    // ------------------------------------------------------------------
    // Stage interconnect
    // ------------------------------------------------------------------
    wire        [1:0]  rom16_state, rom8_state, rom4_state, rom2_state;
    wire signed [10:0] rom16_w_r, rom16_w_i, rom8_w_r, rom8_w_i;
    wire signed [10:0] rom4_w_r,  rom4_w_i,  rom2_w_r, rom2_w_i;

    wire signed [23:0] shift_16_dout_r, shift_16_dout_i;
    wire signed [23:0] shift_8_dout_r,  shift_8_dout_i;
    wire signed [23:0] shift_4_dout_r,  shift_4_dout_i;
    wire signed [23:0] shift_2_dout_r,  shift_2_dout_i;
    wire signed [23:0] shift_1_dout_r,  shift_1_dout_i;

    wire signed [23:0] radix_no1_op_r, radix_no1_op_i, radix_no1_delay_r, radix_no1_delay_i;
    wire signed [23:0] radix_no2_op_r, radix_no2_op_i, radix_no2_delay_r, radix_no2_delay_i;
    wire signed [23:0] radix_no3_op_r, radix_no3_op_i, radix_no3_delay_r, radix_no3_delay_i;
    wire signed [23:0] radix_no4_op_r, radix_no4_op_i, radix_no4_delay_r, radix_no4_delay_i;
    wire signed [23:0] radix_no5_delay_r, radix_no5_delay_i;
    wire signed [23:0] out_r, out_i;

    wire radix_no1_outvalid, radix_no2_outvalid;
    wire radix_no3_outvalid, radix_no4_outvalid;
    wire radix_no5_outvalid_unused;

    // ------------------------------------------------------------------
    // Stage 1 : delay 16
    // ------------------------------------------------------------------
    radix2 radix_no1 (
        .state   (rom16_state),
        .din_a_r (shift_16_dout_r),   .din_a_i (shift_16_dout_i),
        .din_b_r (din_r_ext),         .din_b_i (din_i_ext),
        .w_r     (rom16_w_r),         .w_i     (rom16_w_i),
        .op_r    (radix_no1_op_r),    .op_i    (radix_no1_op_i),
        .delay_r (radix_no1_delay_r), .delay_i (radix_no1_delay_i),
        .outvalid(radix_no1_outvalid)
    );

    shift_16 u_shift_16 (
        .clk(clk), .reset(reset), .in_valid(in_valid_q),
        .din_r (radix_no1_delay_r), .din_i (radix_no1_delay_i),
        .dout_r(shift_16_dout_r),   .dout_i(shift_16_dout_i)
    );

    // in_valid (RAW, not in_valid_q): ROM_16 registers its outputs internally,
    // so its counter must run one cycle early to keep the twiddle aligned.
    ROM_16 u_rom16 (
        .clk(clk), .in_valid(in_valid), .reset(reset),
        .w_r(rom16_w_r), .w_i(rom16_w_i), .state(rom16_state)
    );

    // ------------------------------------------------------------------
    // PIPELINE REGISTER between stage 1 and stage 2
    //
    //   radix_no1 holds the 11x25 multiplier and measured 998 ps on its own
    //   -- 39% of the whole critical path. Everything downstream (stages 2-5)
    //   is adders totalling ~1086 ps. Splitting here balances the two halves.
    //
    //   Only the OP path is registered. delay_r/delay_i still feed shift_16
    //   directly, because that is radix_no1's own feedback line.
    //
    //   outvalid is registered alongside the data, and the registered copy
    //   drives ROM_8 and shift_8. The whole downstream chain is self-timed
    //   off that valid, so delaying it shifts stages 2-5 by exactly one cycle
    //   and keeps every stage aligned with its own control. No other change
    //   is needed anywhere.
    //
    //   Cost: latency goes from 65 to 66 cycles. Outputs are bit-identical.
    // ------------------------------------------------------------------
    reg signed [23:0] radix_no1_op_r_q, radix_no1_op_i_q;
    reg               radix_no1_outvalid_q;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            radix_no1_op_r_q     <= 24'sd0;
            radix_no1_op_i_q     <= 24'sd0;
            radix_no1_outvalid_q <= 1'b0;
        end else begin
            radix_no1_op_r_q     <= radix_no1_op_r;
            radix_no1_op_i_q     <= radix_no1_op_i;
            radix_no1_outvalid_q <= radix_no1_outvalid;
        end
    end

    // ------------------------------------------------------------------
    // Stage 2 : delay 8
    // ------------------------------------------------------------------
    radix2 radix_no2 (
        .state   (rom8_state),
        .din_a_r (shift_8_dout_r),    .din_a_i (shift_8_dout_i),
        .din_b_r (radix_no1_op_r_q),  .din_b_i (radix_no1_op_i_q),
        .w_r     (rom8_w_r),          .w_i     (rom8_w_i),
        .op_r    (radix_no2_op_r),    .op_i    (radix_no2_op_i),
        .delay_r (radix_no2_delay_r), .delay_i (radix_no2_delay_i),
        .outvalid(radix_no2_outvalid)
    );

    shift_8 u_shift_8 (
        .clk(clk), .reset(reset), .in_valid(radix_no1_outvalid_q),
        .din_r (radix_no2_delay_r), .din_i (radix_no2_delay_i),
        .dout_r(shift_8_dout_r),    .dout_i(shift_8_dout_i)
    );

    // UNREGISTERED radix_no1_outvalid: ROM_8 registers its outputs, so its
    // counter must run one cycle early to stay aligned with the data.
    ROM_8 u_rom8 (
        .clk(clk), .in_valid(radix_no1_outvalid), .reset(reset),
        .w_r(rom8_w_r), .w_i(rom8_w_i), .state(rom8_state)
    );

    // ------------------------------------------------------------------
    // PIPELINE REGISTER between stage 2 and stage 3
    //
    //   Measured: ROM_8 decode + radix_no2's multiply = 840 ps, 60% of the
    //   1404 ps path. Stages 1, 2 and 3 each hold a multiplier; isolating
    //   only stage 1 moved the bottleneck here. Same register pattern.
    // ------------------------------------------------------------------
    reg signed [23:0] radix_no2_op_r_q, radix_no2_op_i_q;
    reg               radix_no2_outvalid_q;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            radix_no2_op_r_q     <= 24'sd0;
            radix_no2_op_i_q     <= 24'sd0;
            radix_no2_outvalid_q <= 1'b0;
        end else begin
            radix_no2_op_r_q     <= radix_no2_op_r;
            radix_no2_op_i_q     <= radix_no2_op_i;
            radix_no2_outvalid_q <= radix_no2_outvalid;
        end
    end

    // ------------------------------------------------------------------
    // Stage 3 : delay 4
    // ------------------------------------------------------------------
    radix2 radix_no3 (
        .state   (rom4_state),
        .din_a_r (shift_4_dout_r),    .din_a_i (shift_4_dout_i),
        .din_b_r (radix_no2_op_r_q),  .din_b_i (radix_no2_op_i_q),
        .w_r     (rom4_w_r),          .w_i     (rom4_w_i),
        .op_r    (radix_no3_op_r),    .op_i    (radix_no3_op_i),
        .delay_r (radix_no3_delay_r), .delay_i (radix_no3_delay_i),
        .outvalid(radix_no3_outvalid)
    );

    shift_4 u_shift_4 (
        .clk(clk), .reset(reset), .in_valid(radix_no2_outvalid_q),
        .din_r (radix_no3_delay_r), .din_i (radix_no3_delay_i),
        .dout_r(shift_4_dout_r),    .dout_i(shift_4_dout_i)
    );

    // UNREGISTERED radix_no2_outvalid, same reason as ROM_8 above.
    ROM_4 u_rom4 (
        .clk(clk), .in_valid(radix_no2_outvalid), .reset(reset),
        .w_r(rom4_w_r), .w_i(rom4_w_i), .state(rom4_state)
    );

    // ------------------------------------------------------------------
    // PIPELINE REGISTER between stage 3 and stage 4
    //
    //   radix_no3 is the last stage holding a real multiplier. Stages 4 and 5
    //   use twiddles of only 1 and -j, which Genus optimises away, so no
    //   further register is needed after this one.
    // ------------------------------------------------------------------
    reg signed [23:0] radix_no3_op_r_q, radix_no3_op_i_q;
    reg               radix_no3_outvalid_q;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            radix_no3_op_r_q     <= 24'sd0;
            radix_no3_op_i_q     <= 24'sd0;
            radix_no3_outvalid_q <= 1'b0;
        end else begin
            radix_no3_op_r_q     <= radix_no3_op_r;
            radix_no3_op_i_q     <= radix_no3_op_i;
            radix_no3_outvalid_q <= radix_no3_outvalid;
        end
    end

    // ------------------------------------------------------------------
    // Stage 4 : delay 2
    // ------------------------------------------------------------------
    radix2 radix_no4 (
        .state   (rom2_state),
        .din_a_r (shift_2_dout_r),    .din_a_i (shift_2_dout_i),
        .din_b_r (radix_no3_op_r_q),  .din_b_i (radix_no3_op_i_q),
        .w_r     (rom2_w_r),          .w_i     (rom2_w_i),
        .op_r    (radix_no4_op_r),    .op_i    (radix_no4_op_i),
        .delay_r (radix_no4_delay_r), .delay_i (radix_no4_delay_i),
        .outvalid(radix_no4_outvalid)
    );

    shift_2 u_shift_2 (
        .clk(clk), .reset(reset), .in_valid(radix_no3_outvalid_q),
        .din_r (radix_no4_delay_r), .din_i (radix_no4_delay_i),
        .dout_r(shift_2_dout_r),    .dout_i(shift_2_dout_i)
    );

    ROM_2 u_rom2 (
        .clk(clk), .in_valid(radix_no3_outvalid_q), .reset(reset),
        .w_r(rom2_w_r), .w_i(rom2_w_i), .state(rom2_state)
    );

    // ------------------------------------------------------------------
    // Stage 5 : delay 1, twiddle fixed at 1 (no ROM needed)
    // ------------------------------------------------------------------
    reg        r4_valid;
    reg        s5_count;
    wire [1:0] no5_state = (!r4_valid) ? 2'b00 : (s5_count ? 2'b10 : 2'b01);

    radix2 radix_no5 (
        .state   (no5_state),
        .din_a_r (shift_1_dout_r),    .din_a_i (shift_1_dout_i),
        .din_b_r (radix_no4_op_r),    .din_b_i (radix_no4_op_i),
        .w_r     (11'sd256),          .w_i     (11'sd0),
        .op_r    (out_r),             .op_i    (out_i),
        .delay_r (radix_no5_delay_r), .delay_i (radix_no5_delay_i),
        .outvalid(radix_no5_outvalid_unused)
    );

    shift_1 u_shift_1 (
        .clk(clk), .reset(reset), .in_valid(radix_no4_outvalid),
        .din_r (radix_no5_delay_r), .din_i (radix_no5_delay_i),
        .dout_r(shift_1_dout_r),    .dout_i(shift_1_dout_i)
    );

    // ------------------------------------------------------------------
    // Control
    //   y_1     : index of the sample leaving stage 5, in bit-reversed order
    //   wr_addr : natural-order address = bit-reverse(y_1)
    //   over    : all 32 results captured
    // ------------------------------------------------------------------
    reg  [5:0] count_y;
    reg        over;

    wire [4:0] y_1     = (count_y != 6'd0) ? (count_y[4:0] - 5'd1) : 5'd0;
    wire [4:0] wr_addr = {y_1[0], y_1[1], y_1[2], y_1[3], y_1[4]};

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            din_r_q    <= 12'sd0;
            din_i_q    <= 12'sd0;
            in_valid_q <= 1'b0;
            r4_valid   <= 1'b0;
            s5_count   <= 1'b0;
            count_y    <= 6'd0;
            over       <= 1'b0;
        end else begin
            din_r_q    <= din_r;
            din_i_q    <= din_i;
            in_valid_q <= in_valid;
            r4_valid   <= radix_no4_outvalid;
            if (r4_valid)           s5_count <= ~s5_count;
            if (radix_no4_outvalid) count_y  <= count_y + 6'd1;
            if (y_1 == 5'd31)       over     <= 1'b1;
        end
    end

    // ------------------------------------------------------------------
    // Result buffer, written in natural order
    // ------------------------------------------------------------------
    reg signed [15:0] result_r [0:31];
    reg signed [15:0] result_i [0:31];
    integer k;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            for (k = 0; k < 32; k = k + 1) begin
                result_r[k] <= 16'sd0;
                result_i[k] <= 16'sd0;
            end
        end else if (!over) begin
            result_r[wr_addr] <= out_r[23:8];
            result_i[wr_addr] <= out_i[23:8];
        end
    end

    // ------------------------------------------------------------------
    // Output streaming: X[0] .. X[31], out_valid high for exactly 32 cycles
    // ------------------------------------------------------------------
    reg [4:0] rd_ptr;
    reg       done;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            out_valid <= 1'b0;
            dout_r    <= 16'sd0;
            dout_i    <= 16'sd0;
            rd_ptr    <= 5'd0;
            done      <= 1'b0;
        end else if (over && !done) begin
            out_valid <= 1'b1;
            dout_r    <= result_r[rd_ptr];
            dout_i    <= result_i[rd_ptr];
            rd_ptr    <= rd_ptr + 5'd1;
            if (rd_ptr == 5'd31) done <= 1'b1;
        end else begin
            out_valid <= 1'b0;
        end
    end

endmodule
