`default_nettype none

// G2.1 scratchpad. Four independent regions, eight byte banks each.
// Client 0 wins a region. Other regions may grant in the same cycle.
// Read data is registered on the accept edge. This file is not a
// verification result.
module tpu_spad #(
  parameter integer CAP_A   = 32768,
  parameter integer CAP_W   = 32768,
  parameter integer CAP_ACC = 16384,
  parameter integer CAP_O   = 16384
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic [3:0]        req_valid,
  output logic [3:0]        req_ready,
  input  logic [3:0][1:0]   region,
  input  logic [3:0][31:0]  addr,
  input  logic [3:0]        write,
  input  logic [3:0][63:0]  wdata,
  input  logic [3:0][7:0]   wstrb,
  input  logic [3:0][3:0]   nbytes,
  output logic [3:0]        resp_valid,
  input  logic [3:0]        resp_ready,
  output logic [3:0][63:0]  rdata,
  output logic [3:0]        error,
  output logic [31:0]       conflict_cycles,
  output logic [31:0]       wait_cycles,
  output logic [31:0]       bank_conflict_cycles
);
  localparam logic [1:0] RGN_A   = 2'd0;
  localparam logic [1:0] RGN_W   = 2'd1;
  localparam logic [1:0] RGN_ACC = 2'd2;
  localparam logic [1:0] RGN_O   = 2'd3;

  localparam integer DEPTH_A   = (CAP_A   + 7) / 8;
  localparam integer DEPTH_W   = (CAP_W   + 7) / 8;
  localparam integer DEPTH_ACC = (CAP_ACC + 7) / 8;
  localparam integer DEPTH_O   = (CAP_O   + 7) / 8;
  localparam integer ROW_A   = (DEPTH_A   > 1) ? $clog2(DEPTH_A)   : 1;
  localparam integer ROW_W   = (DEPTH_W   > 1) ? $clog2(DEPTH_W)   : 1;
  localparam integer ROW_ACC = (DEPTH_ACC > 1) ? $clog2(DEPTH_ACC) : 1;
  localparam integer ROW_O   = (DEPTH_O   > 1) ? $clog2(DEPTH_O)   : 1;

  // Plain arrays. Bank is the outer index. Reset does not clear these.
  logic [7:0] bank_a   [0:7][0:DEPTH_A-1];
  logic [7:0] bank_w   [0:7][0:DEPTH_W-1];
  logic [7:0] bank_acc [0:7][0:DEPTH_ACC-1];
  logic [7:0] bank_o   [0:7][0:DEPTH_O-1];

  logic [3:0] eligible;
  logic [3:0] grant;
  logic       conflict_hit;
  logic [2:0] wait_inc;
  logic       bank_conflict_hit;

  generate
    if ((CAP_A < 1) || (CAP_W < 1) || (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_cap
      initial $error("tpu_spad capacity parameters must be positive");
    end
  endgenerate

  function automatic logic [31:0] region_cap(input logic [1:0] rgn);
    case (rgn)
      RGN_A:   region_cap = 32'(CAP_A);
      RGN_W:   region_cap = 32'(CAP_W);
      RGN_ACC: region_cap = 32'(CAP_ACC);
      RGN_O:   region_cap = 32'(CAP_O);
      default: region_cap = '0;
    endcase
  endfunction

  // Whole-span check. True means accept with error and modify nothing.
  function automatic logic request_error(
    input logic [1:0]  rgn,
    input logic [31:0] base,
    input logic        wr,
    input logic [7:0]  strb,
    input logic [3:0]  n
  );
    logic [32:0] base_w;
    logic [32:0] end_w;
    logic [32:0] cap_w;
    logic [7:0]  legal_lanes;
    integer      k;
    logic        bad;
    begin
      base_w = {1'b0, base};
      end_w = base_w + {29'd0, n};
      cap_w = {1'b0, region_cap(rgn)};
      legal_lanes = '0;
      for (k = 0; k < 8; k = k + 1) begin
        if (k < integer'(n))
          legal_lanes[k] = 1'b1;
      end
      bad = 1'b0;
      if ((n == 4'd0) || (n > 4'd8))
        bad = 1'b1;
      if ((base_w >= cap_w) || (end_w > cap_w))
        bad = 1'b1;
      if (wr && ((strb & ~legal_lanes) != 8'h00))
        bad = 1'b1;
      request_error = bad;
    end
  endfunction

  // Illegal nbytes contributes no banks. Legal nbytes is 1..8.
  // Only addr[2:0] matters: (addr+k) % 8 wraps in three bits.
  function automatic logic [7:0] bank_set(
    input logic [2:0] bank0,
    input logic [3:0] n
  );
    logic [7:0] m;
    logic [2:0] bank;
    integer     k;
    begin
      m = '0;
      if ((n >= 4'd1) && (n <= 4'd8)) begin
        for (k = 0; k < 8; k = k + 1) begin
          if (k < integer'(n)) begin
            bank = 3'(bank0 + 3'(k));
            m[bank] = 1'b1;
          end
        end
      end
      bank_set = m;
    end
  endfunction

  function automatic logic [63:0] gather(
    input logic [1:0]  rgn,
    input logic [31:0] base,
    input logic [3:0]  n
  );
    logic [63:0] d;
    logic [31:0] ba;
    logic [2:0]  bank;
    integer      k;
    begin
      d = '0;
      for (k = 0; k < 8; k = k + 1) begin
        if (k < integer'(n)) begin
          ba = base + 32'(k);
          bank = ba[2:0];
          case (rgn)
            RGN_A:   d[k*8 +: 8] = bank_a[bank][ROW_A'(ba >> 3)];
            RGN_W:   d[k*8 +: 8] = bank_w[bank][ROW_W'(ba >> 3)];
            RGN_ACC: d[k*8 +: 8] = bank_acc[bank][ROW_ACC'(ba >> 3)];
            RGN_O:   d[k*8 +: 8] = bank_o[bank][ROW_O'(ba >> 3)];
            default: d[k*8 +: 8] = 8'h00;
          endcase
        end
      end
      gather = d;
    end
  endfunction

  // Eligible clients only. Lowest index targeting a region wins.
  // req_ready is that grant. It does not feed back into eligibility.
  always_comb begin
    integer i;
    integer j;
    logic   lower_hit;
    eligible = '0;
    grant = '0;
    lower_hit = 1'b0;
    for (i = 0; i < 4; i = i + 1)
      eligible[i] = rst_n && req_valid[i] && !resp_valid[i];
    for (i = 0; i < 4; i = i + 1) begin
      lower_hit = 1'b0;
      for (j = 0; j < i; j = j + 1) begin
        if (eligible[j] && (region[j] == region[i]))
          lower_hit = 1'b1;
      end
      grant[i] = eligible[i] && !lower_hit;
    end
    req_ready = grant;
  end

  // conflict: an eligible client lost its region.
  // wait: req_valid && !req_ready, including response backpressure.
  // bank conflict: a losing eligible client shares a bank with the winner.
  function automatic logic bank_conflict_now;
    integer     i;
    integer     j;
    logic [7:0] mine;
    logic [7:0] winner_banks;
    begin
      bank_conflict_now = 1'b0;
      mine = '0;
      winner_banks = '0;
      for (i = 0; i < 4; i = i + 1) begin
        if (eligible[i] && !grant[i]) begin
          mine = bank_set(addr[i][2:0], nbytes[i]);
          for (j = 0; j < 4; j = j + 1) begin
            if (grant[j] && (region[j] == region[i])) begin
              winner_banks = bank_set(addr[j][2:0], nbytes[j]);
              if ((mine & winner_banks) != 8'h00)
                bank_conflict_now = 1'b1;
            end
          end
        end
      end
    end
  endfunction

  always_comb begin
    integer i;
    conflict_hit = |(eligible & ~grant);
    wait_inc = '0;
    for (i = 0; i < 4; i = i + 1) begin
      if (req_valid[i] && !req_ready[i])
        wait_inc = wait_inc + 3'd1;
    end
    bank_conflict_hit = bank_conflict_now();
  end

  always_ff @(posedge clk) begin
    integer      ci;
    integer      lane;
    logic        bad;
    logic [63:0] rd;
    logic [31:0] ba;
    logic [2:0]  bank;
    logic [7:0]  byte_d;
    if (!rst_n) begin
      resp_valid <= '0;
      rdata <= '0;
      error <= '0;
      conflict_cycles <= '0;
      wait_cycles <= '0;
      bank_conflict_cycles <= '0;
    end else begin
      conflict_cycles <= conflict_cycles + {31'd0, conflict_hit};
      wait_cycles <= wait_cycles + {29'd0, wait_inc};
      bank_conflict_cycles <= bank_conflict_cycles + {31'd0, bank_conflict_hit};

      for (ci = 0; ci < 4; ci = ci + 1) begin
        if (grant[ci]) begin
          bad = request_error(region[ci], addr[ci], write[ci], wstrb[ci], nbytes[ci]);
          if (!bad && !write[ci])
            rd = gather(region[ci], addr[ci], nbytes[ci]);
          else
            rd = '0;
          resp_valid[ci] <= 1'b1;
          error[ci] <= bad;
          rdata[ci] <= rd;
          if (!bad && write[ci]) begin
            for (lane = 0; lane < 8; lane = lane + 1) begin
              if ((lane < integer'(nbytes[ci])) && wstrb[ci][lane]) begin
                ba = addr[ci] + 32'(lane);
                bank = ba[2:0];
                byte_d = wdata[ci][lane*8 +: 8];
                case (region[ci])
                  RGN_A:   bank_a[bank][ROW_A'(ba >> 3)] <= byte_d;
                  RGN_W:   bank_w[bank][ROW_W'(ba >> 3)] <= byte_d;
                  RGN_ACC: bank_acc[bank][ROW_ACC'(ba >> 3)] <= byte_d;
                  RGN_O:   bank_o[bank][ROW_O'(ba >> 3)] <= byte_d;
                  default: ;
                endcase
              end
            end
          end
        end else if (resp_valid[ci] && resp_ready[ci]) begin
          resp_valid[ci] <= 1'b0;
        end
      end
    end
  end
endmodule

`default_nettype wire
