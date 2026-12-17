`default_nettype none

// Edge skew only. Row i waits i enabled steps. Column j waits j enabled steps.
// Lane 0 is combinational on a step cycle and holds the last accepted beat
// while stalled, so a stall does not sample new inputs and does not add a hop.
module tpu_skew #(
  parameter int R = 4,
  parameter int C = 4
) (
  input  logic               clk,
  input  logic               rst_n,
  input  logic               clear,
  input  logic               step,
  input  logic [R*8-1:0]     raw_a,
  input  logic [R-1:0]       raw_a_mask,
  input  logic [C*8-1:0]     raw_w,
  input  logic [C-1:0]       raw_w_mask,
  output logic [R*8-1:0]     a_edge,
  output logic [R-1:0]       a_mask,
  output logic [C*8-1:0]     w_edge,
  output logic [C-1:0]       w_mask
);
  wire live;
  assign live = rst_n && !clear && step;

  genvar i;
  generate
    for (i = 0; i < R; i = i + 1) begin : g_a
      if (i == 0) begin : g0
        logic [7:0] hold_d;
        logic       hold_v;
        always_ff @(posedge clk) begin
          if (!rst_n || clear) begin
            hold_d <= '0;
            hold_v <= 1'b0;
          end else if (step) begin
            hold_d <= raw_a[7:0];
            hold_v <= raw_a_mask[0];
          end
        end
`ifdef VERILATOR
        // Stall does not sample. Clear/reset leaves no valid in this lane.
        logic       a0_seen = 1'b0;
        logic       a0_rst, a0_clear, a0_step;
        logic [7:0] a0_d;
        logic       a0_v;
        always_ff @(posedge clk) begin
          if (rst_n && !clear && !step) begin
            assert (a_edge[7:0] == hold_d);
            assert (a_mask[0] == hold_v);
          end
          if (a0_seen) begin
            if (!a0_rst || a0_clear) begin
              assert (hold_d == 8'h00);
              assert (hold_v == 1'b0);
            end else if (!a0_step) begin
              assert (hold_d == a0_d);
              assert (hold_v == a0_v);
            end
          end
          a0_seen  <= 1'b1;
          a0_rst   <= rst_n;
          a0_clear <= clear;
          a0_step  <= step;
          a0_d     <= hold_d;
          a0_v     <= hold_v;
        end
`endif
        assign a_edge[7:0] = live ? raw_a[7:0] : hold_d;
        assign a_mask[0]   = live ? raw_a_mask[0] : hold_v;
      end else begin : gn
        localparam int DEPTH = i;
        logic [7:0] dly [0:DEPTH-1];
        logic       vld [0:DEPTH-1];
        integer s;
        always_ff @(posedge clk) begin
          if (!rst_n || clear) begin
            for (s = 0; s < DEPTH; s = s + 1) begin
              dly[s] <= '0;
              vld[s] <= 1'b0;
            end
          end else if (step) begin
            dly[0] <= raw_a[i*8 +: 8];
            vld[0] <= raw_a_mask[i];
            for (s = 1; s < DEPTH; s = s + 1) begin
              dly[s] <= dly[s-1];
              vld[s] <= vld[s-1];
            end
          end
        end
`ifdef VERILATOR
        // Stall does not shift or sample. Clear/reset zeros every stage.
        logic [7:0] ad_q [0:DEPTH-1];
        logic       av_q [0:DEPTH-1];
        logic       ad_seen = 1'b0;
        logic       ad_rst, ad_clear, ad_step;
        integer     ad_k;
        always_ff @(posedge clk) begin
          if (ad_seen) begin
            if (!ad_rst || ad_clear) begin
              for (ad_k = 0; ad_k < DEPTH; ad_k = ad_k + 1) begin
                assert (dly[ad_k] == 8'h00);
                assert (vld[ad_k] == 1'b0);
              end
            end else if (!ad_step) begin
              for (ad_k = 0; ad_k < DEPTH; ad_k = ad_k + 1) begin
                assert (dly[ad_k] == ad_q[ad_k]);
                assert (vld[ad_k] == av_q[ad_k]);
              end
            end
          end
          ad_seen  <= 1'b1;
          ad_rst   <= rst_n;
          ad_clear <= clear;
          ad_step  <= step;
          for (ad_k = 0; ad_k < DEPTH; ad_k = ad_k + 1) begin
            ad_q[ad_k] <= dly[ad_k];
            av_q[ad_k] <= vld[ad_k];
          end
        end
`endif
        assign a_edge[i*8 +: 8] = dly[DEPTH-1];
        assign a_mask[i]        = vld[DEPTH-1];
      end
    end
  endgenerate

  genvar j;
  generate
    for (j = 0; j < C; j = j + 1) begin : g_w
      if (j == 0) begin : g0
        logic [7:0] hold_d;
        logic       hold_v;
        always_ff @(posedge clk) begin
          if (!rst_n || clear) begin
            hold_d <= '0;
            hold_v <= 1'b0;
          end else if (step) begin
            hold_d <= raw_w[7:0];
            hold_v <= raw_w_mask[0];
          end
        end
`ifdef VERILATOR
        logic       w0_seen = 1'b0;
        logic       w0_rst, w0_clear, w0_step;
        logic [7:0] w0_d;
        logic       w0_v;
        always_ff @(posedge clk) begin
          if (rst_n && !clear && !step) begin
            assert (w_edge[7:0] == hold_d);
            assert (w_mask[0] == hold_v);
          end
          if (w0_seen) begin
            if (!w0_rst || w0_clear) begin
              assert (hold_d == 8'h00);
              assert (hold_v == 1'b0);
            end else if (!w0_step) begin
              assert (hold_d == w0_d);
              assert (hold_v == w0_v);
            end
          end
          w0_seen  <= 1'b1;
          w0_rst   <= rst_n;
          w0_clear <= clear;
          w0_step  <= step;
          w0_d     <= hold_d;
          w0_v     <= hold_v;
        end
`endif
        assign w_edge[7:0] = live ? raw_w[7:0] : hold_d;
        assign w_mask[0]   = live ? raw_w_mask[0] : hold_v;
      end else begin : gn
        localparam int DEPTH = j;
        logic [7:0] dly [0:DEPTH-1];
        logic       vld [0:DEPTH-1];
        integer s;
        always_ff @(posedge clk) begin
          if (!rst_n || clear) begin
            for (s = 0; s < DEPTH; s = s + 1) begin
              dly[s] <= '0;
              vld[s] <= 1'b0;
            end
          end else if (step) begin
            dly[0] <= raw_w[j*8 +: 8];
            vld[0] <= raw_w_mask[j];
            for (s = 1; s < DEPTH; s = s + 1) begin
              dly[s] <= dly[s-1];
              vld[s] <= vld[s-1];
            end
          end
        end
`ifdef VERILATOR
        logic [7:0] wd_q [0:DEPTH-1];
        logic       wv_q [0:DEPTH-1];
        logic       wd_seen = 1'b0;
        logic       wd_rst, wd_clear, wd_step;
        integer     wd_k;
        always_ff @(posedge clk) begin
          if (wd_seen) begin
            if (!wd_rst || wd_clear) begin
              for (wd_k = 0; wd_k < DEPTH; wd_k = wd_k + 1) begin
                assert (dly[wd_k] == 8'h00);
                assert (vld[wd_k] == 1'b0);
              end
            end else if (!wd_step) begin
              for (wd_k = 0; wd_k < DEPTH; wd_k = wd_k + 1) begin
                assert (dly[wd_k] == wd_q[wd_k]);
                assert (vld[wd_k] == wv_q[wd_k]);
              end
            end
          end
          wd_seen  <= 1'b1;
          wd_rst   <= rst_n;
          wd_clear <= clear;
          wd_step  <= step;
          for (wd_k = 0; wd_k < DEPTH; wd_k = wd_k + 1) begin
            wd_q[wd_k] <= dly[wd_k];
            wv_q[wd_k] <= vld[wd_k];
          end
        end
`endif
        assign w_edge[j*8 +: 8] = dly[DEPTH-1];
        assign w_mask[j]        = vld[DEPTH-1];
      end
    end
  endgenerate
endmodule

`default_nettype wire
