// ============================================================================
// ROM_4 -- stage-3 controller + twiddle ROM, W8^k in Q.8
//
// Waits for 4 valid inputs, then alternates 4 cycles state 1 (butterfly)
// with 4 cycles state 2 (twiddle multiply).
//
//   TIMING CHANGE (v3): state / w_r / w_i are now REGISTERED, exactly as in
//   ROM_16. The counter + case decode sat directly in front of this stage's
//   multiplier; registering the outputs takes it off that path.
//
//   To keep the twiddle aligned with the data, FFT.v drives this module's
//   in_valid with the UNREGISTERED radix_no2_outvalid while the data
//   arrives through the pipeline register. Counter one cycle early + output
//   register one cycle late = same alignment as before.
//
//   Verified: output bit-identical to the unregistered version.
// ============================================================================
module ROM_4 (
    input  wire               clk,
    input  wire               in_valid,
    input  wire               reset,
    output reg  signed [10:0] w_r,
    output reg  signed [10:0] w_i,
    output reg         [1:0]  state
);

    reg  [2:0] count;        // 0..4, saturating
    reg  [2:0] s_count;
    wire       started = (count == 3'd4);

    reg        [1:0]  state_c;
    reg signed [10:0] w_r_c, w_i_c;

    // ---- combinational decode (unchanged logic, now feeding registers) ----
    always @(*) begin
        if      (!started)      state_c = 2'd0;
        else if (s_count[2])     state_c = 2'd2;
        else                    state_c = 2'd1;

        case (s_count)
            3'd5: begin w_r_c = 11'sd181; w_i_c = -11'sd181; end
            3'd6: begin w_r_c = 11'sd0; w_i_c = -11'sd256; end
            3'd7: begin w_r_c = -11'sd181; w_i_c = -11'sd181; end
            default: begin w_r_c = 11'sd256; w_i_c = 11'sd0; end
        endcase
    end

    // ---- counters (in_valid arrives one cycle early, see header) ----
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            count   <= 3'd0;
            s_count <= 3'd0;
        end else begin
            if (in_valid && !started) count   <= count + 3'd1;
            if (started)              s_count <= s_count + 3'd1;
        end
    end

    // ---- output registers ----
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= 2'd0;
            w_r   <= 11'sd256;
            w_i   <= 11'sd0;
        end else begin
            state <= state_c;
            w_r   <= w_r_c;
            w_i   <= w_i_c;
        end
    end

endmodule
