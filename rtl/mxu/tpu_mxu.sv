`default_nettype none

// R by C output-stationary array. partial[(i*C+j)*32 +: 32] is PE(i,j).
module tpu_mxu #(
  parameter int R = 4,
  parameter int C = 4
) (
  input  logic                 clk,
  input  logic                 rst_n,
  input  logic                 clear,
  input  logic                 step,
  input  logic [R*8-1:0]       a_edge,
  input  logic [R-1:0]         a_mask,
  input  logic [C*8-1:0]       w_edge,
  input  logic [C-1:0]         w_mask,
  output logic [R*C*32-1:0]    partial
);
  wire [7:0] a_h  [0:R-1][0:C];
  wire       a_hv [0:R-1][0:C];
  wire [7:0] b_v  [0:R][0:C-1];
  wire       b_vv [0:R][0:C-1];
  wire [31:0] acc_w [0:R-1][0:C-1];

  genvar i, j;
  generate
    for (i = 0; i < R; i = i + 1) begin : g_arow
      assign a_h[i][0]  = a_edge[i*8 +: 8];
      assign a_hv[i][0] = a_mask[i];
    end
    for (j = 0; j < C; j = j + 1) begin : g_wcol
      assign b_v[0][j]  = w_edge[j*8 +: 8];
      assign b_vv[0][j] = w_mask[j];
    end
    for (i = 0; i < R; i = i + 1) begin : g_i
      for (j = 0; j < C; j = j + 1) begin : g_j
        tpu_pe u_pe (
          .clk  (clk),
          .rst_n(rst_n),
          .clear(clear),
          .step (step),
          .a_i  (a_h[i][j]),
          .a_v  (a_hv[i][j]),
          .b_i  (b_v[i][j]),
          .b_v  (b_vv[i][j]),
          .a_o  (a_h[i][j+1]),
          .a_vo (a_hv[i][j+1]),
          .b_o  (b_v[i+1][j]),
          .b_vo (b_vv[i+1][j]),
          .acc  (acc_w[i][j])
        );
        assign partial[(i*C+j)*32 +: 32] = acc_w[i][j];
      end
    end
  endgenerate

`ifdef VERILATOR
  // Stall holds the partial vector with the PE rule. Simulation only.
  logic                  mon_seen = 1'b0;
  logic                  mon_rst, mon_clear, mon_step;
  logic [R*C*32-1:0]     mon_partial = '0;
  always_ff @(posedge clk) begin
    if (mon_seen && mon_rst && !mon_clear && !mon_step)
      assert (partial == mon_partial);
    mon_seen    <= 1'b1;
    mon_rst     <= rst_n;
    mon_clear   <= clear;
    mon_step    <= step;
    mon_partial <= partial;
  end
`endif
endmodule

// Sim top. Wires skew edges into the array. Not a separate architectural block.
module tpu_array #(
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
  output logic [R*C*32-1:0]  partial
);
  wire [R*8-1:0] a_edge;
  wire [R-1:0]   a_mask;
  wire [C*8-1:0] w_edge;
  wire [C-1:0]   w_mask;

  tpu_skew #(.R(R), .C(C)) u_skew (
    .clk       (clk),
    .rst_n     (rst_n),
    .clear     (clear),
    .step      (step),
    .raw_a     (raw_a),
    .raw_a_mask(raw_a_mask),
    .raw_w     (raw_w),
    .raw_w_mask(raw_w_mask),
    .a_edge    (a_edge),
    .a_mask    (a_mask),
    .w_edge    (w_edge),
    .w_mask    (w_mask)
  );

  tpu_mxu #(.R(R), .C(C)) u_mxu (
    .clk    (clk),
    .rst_n  (rst_n),
    .clear  (clear),
    .step   (step),
    .a_edge (a_edge),
    .a_mask (a_mask),
    .w_edge (w_edge),
    .w_mask (w_mask),
    .partial(partial)
  );
endmodule

`default_nettype wire
