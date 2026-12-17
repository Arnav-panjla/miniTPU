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

`ifdef FORMAL
  `define TPU_PE_MON
`endif
`ifdef VERILATOR
  `define TPU_PE_MON
`endif
`ifdef TPU_PE_MON
  // Contract monitor. Samples the deciding inputs and checks the committed
  // outputs on the following edge. Does not drive the PE ports.
  logic        mon_seen = 1'b0;
  logic        mon_rst, mon_clear, mon_step, mon_av, mon_bv;
  logic [7:0]  mon_ai, mon_bi, mon_ao, mon_bo;
  logic        mon_avo, mon_bvo;
  logic [31:0] mon_acc;

  always_ff @(posedge clk) begin
    if (mon_seen) begin
      if (!mon_rst || mon_clear) begin
        assert (a_o == 8'h00 && a_vo == 1'b0 && b_o == 8'h00 && b_vo == 1'b0 && acc == 32'h0);
      end else if (!mon_step) begin
        assert (a_o == mon_ao && a_vo == mon_avo && b_o == mon_bo && b_vo == mon_bvo && acc == mon_acc);
      end else begin
        assert (a_o == mon_ai && a_vo == mon_av && b_o == mon_bi && b_vo == mon_bv);
        if (mon_av && mon_bv)
          assert (acc == mac_add(mon_acc, mon_ai, mon_bi));
        else
          assert (acc == mon_acc);
      end
    end
    mon_seen  <= 1'b1;
    mon_rst   <= rst_n;
    mon_clear <= clear;
    mon_step  <= step;
    mon_ai    <= a_i;
    mon_av    <= a_v;
    mon_bi    <= b_i;
    mon_bv    <= b_v;
    mon_ao    <= a_o;
    mon_avo   <= a_vo;
    mon_bo    <= b_o;
    mon_bvo   <= b_vo;
    mon_acc   <= acc;
  end
`endif
`ifdef TPU_PE_MON
  `undef TPU_PE_MON
`endif
endmodule

`default_nettype wire
