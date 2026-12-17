// ============================================================================
// ROM_16 -- stage-1 controller + twiddle ROM, W32^k in Q.8
//
//   count  0..15 : state 0  (fill the 16-deep delay line)
//   count 16..31 : state 1  (butterfly)
//   count 32..47 : state 2  (twiddle multiply, k = count - 32)
//   count 48     : state 3  (idle; the counter stops here)
//
//   TIMING CHANGE (v2): state / w_r / w_i are now REGISTERED.
//   The counter + case decode measured 366 ps on the critical path, sitting
//   directly in front of the multiplier in radix_no1. Registering the outputs
//   removes that 366 ps from the multiply path entirely.
//
//   To keep the twiddle aligned with the data, the counter must run one cycle
//   earlier, so FFT.v now drives this module's in_valid with the RAW in_valid
//   instead of the registered in_valid_q. Counter one cycle early + output
//   register one cycle late = same alignment as before.
//
//   Verified: output bit-identical to the unregistered version.
// ============================================================================
module ROM_16 (
    input  wire               clk,
    input  wire               in_valid,
    input  wire               reset,
    output reg  signed [10:0] w_r,
    output reg  signed [10:0] w_i,
    output reg         [1:0]  state
);

    reg [5:0] count;
    reg       valid;

    // ---- combinational decode (unchanged logic, now feeding registers) ----
    reg        [1:0]  state_c;
    reg signed [10:0] w_r_c, w_i_c;

    always @(*) begin
        if      (count < 6'd16) state_c = 2'd0;
        else if (count < 6'd32) state_c = 2'd1;
        else if (count < 6'd48) state_c = 2'd2;
        else                    state_c = 2'd3;

        case (count)
            6'd33: begin w_r_c =  11'sd251; w_i_c = -11'sd50;  end
            6'd34: begin w_r_c =  11'sd237; w_i_c = -11'sd98;  end
            6'd35: begin w_r_c =  11'sd213; w_i_c = -11'sd142; end
            6'd36: begin w_r_c =  11'sd181; w_i_c = -11'sd181; end
            6'd37: begin w_r_c =  11'sd142; w_i_c = -11'sd213; end
            6'd38: begin w_r_c =  11'sd98;  w_i_c = -11'sd237; end
            6'd39: begin w_r_c =  11'sd50;  w_i_c = -11'sd251; end
            6'd40: begin w_r_c =  11'sd0;   w_i_c = -11'sd256; end
            6'd41: begin w_r_c = -11'sd50;  w_i_c = -11'sd251; end
            6'd42: begin w_r_c = -11'sd98;  w_i_c = -11'sd237; end
            6'd43: begin w_r_c = -11'sd142; w_i_c = -11'sd213; end
            6'd44: begin w_r_c = -11'sd181; w_i_c = -11'sd181; end
            6'd45: begin w_r_c = -11'sd213; w_i_c = -11'sd142; end
            6'd46: begin w_r_c = -11'sd237; w_i_c = -11'sd98;  end
            6'd47: begin w_r_c = -11'sd251; w_i_c = -11'sd50;  end
            default: begin w_r_c = 11'sd256; w_i_c = 11'sd0;   end   // W^0, incl. count 32
        endcase
    end

    // ---- counter (driven by the RAW in_valid, one cycle early) ----
    always @(posedge clk or posedge reset) begin
        if (reset) begin
            count <= 6'd0;
            valid <= 1'b0;
        end else if (in_valid || valid) begin
            count <= count + 6'd1;
            valid <= in_valid | (count != 6'd47);
        end
    end

    // ---- output registers: this is what takes the ROM off the mult path ----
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
