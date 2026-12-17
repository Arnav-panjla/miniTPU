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
        assign w_edge[j*8 +: 8] = dly[DEPTH-1];
        assign w_mask[j]        = vld[DEPTH-1];
      end
    end
  endgenerate
endmodule

`default_nettype wire
