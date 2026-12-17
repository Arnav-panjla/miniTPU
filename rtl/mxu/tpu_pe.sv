`default_nettype none

// Output-stationary PE. Forwarding registers are the east/south hop.
// clear beats step. step==0 holds acc and both forwarded beats.
// MAC only when step, both valids, and not clear. Product is signed INT8
// into a wrapping INT32 accumulator.
module tpu_pe (
  input  logic        clk,
  input  logic        rst_n,
  input  logic        clear,
  input  logic        step,
  input  logic [7:0]  a_i,
  input  logic        a_v,
  input  logic [7:0]  b_i,
  input  logic        b_v,
  output logic [7:0]  a_o,
  output logic        a_vo,
  output logic [7:0]  b_o,
  output logic        b_vo,
  output logic [31:0] acc
);
  function automatic logic [31:0] mac_add(
    input logic [31:0] acc_i,
    input logic [7:0]  a,
    input logic [7:0]  b
  );
    logic signed [15:0] sa;
    logic signed [15:0] sb;
    logic signed [15:0] prod;
    begin
      sa = {{8{a[7]}}, a};
      sb = {{8{b[7]}}, b};
      prod = sa * sb;
      mac_add = acc_i + {{16{prod[15]}}, prod};
    end
  endfunction

  always_ff @(posedge clk) begin
    if (!rst_n || clear) begin
      a_o  <= '0;
      a_vo <= 1'b0;
      b_o  <= '0;
      b_vo <= 1'b0;
      acc  <= '0;
    end else if (step) begin
      a_o  <= a_i;
      a_vo <= a_v;
      b_o  <= b_i;
      b_vo <= b_v;
      if (a_v && b_v) begin
        acc <= mac_add(acc, a_i, b_i);
      end
    end
  end
endmodule

`default_nettype wire
