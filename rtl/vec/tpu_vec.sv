`default_nettype none

// Sequential vector engine. One INT32 at a time, one scratchpad client.
// This file is an implementation of ADR-0005. It is not a verification result.
//
// Immediate grant and the scratchpad's one-cycle response give a fixed
// schedule: ADD_BIAS uses three round-trips per element (6 cycles), RELU
// and REQUANT use two (4 cycles). Each round-trip is an accept cycle plus
// the next cycle, which consumes the response. The next request is not
// presented on the consume edge.
module tpu_vec #(
  parameter integer CAP_W   = 32768,
  parameter integer CAP_ACC = 16384,
  parameter integer CAP_O   = 16384
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              cmd_valid,
  output logic              cmd_ready,
  input  logic [1:0]        op,
  input  logic [15:0]       m,
  input  logic [15:0]       n,
  input  logic [15:0]       k,
  input  logic [31:0]       acc_base,
  input  logic [31:0]       other_base,
  input  logic [31:0]       multiplier,
  input  logic [31:0]       shift,
  input  logic              resp_ready,
  output logic              resp_valid,
  output logic [7:0]        status,

  output logic              sp_req_valid,
  input  logic              sp_req_ready,
  output logic [1:0]        sp_region,
  output logic [31:0]       sp_addr,
  output logic              sp_write,
  output logic [63:0]       sp_wdata,
  output logic [7:0]        sp_wstrb,
  output logic [3:0]        sp_nbytes,
  input  logic              sp_resp_valid,
  output logic              sp_resp_ready,
  // Lanes [63:32] are outside a 4-byte INT32 and a 1-byte store response.
  /* verilator lint_off UNUSEDSIGNAL */
  input  logic [63:0]       sp_rdata,
  /* verilator lint_on UNUSEDSIGNAL */
  input  logic              sp_error
);
  localparam logic [1:0] OP_ADD_BIAS = 2'd0;
  localparam logic [1:0] OP_RELU     = 2'd1;
  localparam logic [1:0] OP_REQUANT  = 2'd2;

  localparam logic [1:0] RGN_W   = 2'd1;
  localparam logic [1:0] RGN_ACC = 2'd2;
  localparam logic [1:0] RGN_O   = 2'd3;

  localparam logic [7:0] ST_OK        = 8'd0;
  localparam logic [7:0] ST_BAD_FIELD = 8'd2;
  localparam logic [7:0] ST_RANGE     = 8'd3;
  localparam logic [7:0] ST_ALIGN     = 8'd4;
  localparam logic [7:0] ST_INTERNAL  = 8'd8;

  localparam logic [1:0] S_IDLE = 2'd0;
  localparam logic [1:0] S_REQ  = 2'd1;
  localparam logic [1:0] S_WAIT = 2'd2;
  localparam logic [1:0] S_RESP = 2'd3;

  localparam logic [1:0] PH_ACC  = 2'd0;
  localparam logic [1:0] PH_BIAS = 2'd1;
  localparam logic [1:0] PH_WR   = 2'd2;

  localparam logic [31:0] MULT_MAX = 32'h7FFF_FFFF;

  logic [1:0]  state;
  logic [1:0]  phase;
  logic [1:0]  op_r;
  logic [7:0]  m_r;
  logic [7:0]  n_r;
  logic [7:0]  i_r;
  logic [7:0]  j_r;
  logic [31:0] acc_base_r;
  logic [31:0] other_base_r;
  logic [30:0] mult_r;
  logic [5:0]  shift_r;
  logic [31:0] acc_hold;
  logic [7:0]  status_r;

  logic [1:0]  sp_region_r;
  logic [31:0] sp_addr_r;
  logic        sp_write_r;
  logic [63:0] sp_wdata_r;
  logic [7:0]  sp_wstrb_r;
  logic [3:0]  sp_nbytes_r;

  logic [7:0]  fault_c;

  generate
    if ((CAP_W < 1) || (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_cap
      initial $error("tpu_vec capacity parameters must be positive");
    end
  endgenerate

  // Exclusive end in 33 bits, so a span near 2^32 cannot wrap into range.
  function automatic logic span_outside(
    input logic [31:0] base,
    input logic [31:0] len,
    input logic [31:0] cap
  );
    logic [32:0] span_end;
    begin
      span_end = {1'b0, base} + {1'b0, len};
      span_outside = ({1'b0, base} >= {1'b0, cap}) || (span_end > {1'b0, cap});
    end
  endfunction

  // First matching fault wins. OK is 0. Called before any scratchpad request.
  function automatic logic [7:0] classify(
    input logic [1:0]  op_i,
    input logic [15:0] m_i,
    input logic [15:0] n_i,
    input logic [15:0] k_i,
    input logic [31:0] acc_i,
    input logic [31:0] oth_i,
    input logic [31:0] mult_i,
    input logic [31:0] sh_i
  );
    logic        dims_ok;
    logic [31:0] elems;
    logic [31:0] acc_len;
    logic [31:0] bias_len;
    begin
      dims_ok = (m_i >= 16'd1) && (m_i <= 16'd255) &&
                (n_i >= 16'd1) && (n_i <= 16'd255);
      classify = ST_OK;
      if ((op_i != OP_ADD_BIAS) && (op_i != OP_RELU) && (op_i != OP_REQUANT))
        classify = ST_BAD_FIELD;
      else if (k_i != 16'd0)
        classify = ST_BAD_FIELD;
      else if (!dims_ok)
        classify = ST_BAD_FIELD;
      else if ((op_i == OP_REQUANT) && (mult_i > MULT_MAX))
        classify = ST_BAD_FIELD;
      else if ((op_i == OP_REQUANT) && (sh_i > 32'd62))
        classify = ST_BAD_FIELD;
      else if (acc_i[1:0] != 2'b00)
        classify = ST_ALIGN;
      else if ((op_i == OP_ADD_BIAS) && (oth_i[1:0] != 2'b00))
        classify = ST_ALIGN;
      else begin
        elems = {24'd0, m_i[7:0]} * {24'd0, n_i[7:0]};
        acc_len = {elems[29:0], 2'b00};
        if (span_outside(acc_i, acc_len, 32'(CAP_ACC)))
          classify = ST_RANGE;
        else if (op_i == OP_ADD_BIAS) begin
          bias_len = {22'd0, n_i[7:0], 2'b00};
          if (span_outside(oth_i, bias_len, 32'(CAP_W)))
            classify = ST_RANGE;
        end else if (op_i == OP_REQUANT) begin
          if (span_outside(oth_i, elems, 32'(CAP_O)))
            classify = ST_RANGE;
        end
      end
    end
  endfunction

  // word_addr selects the INT32 address c_base+4*(row*cols+col).
  // Otherwise the address is the INT8 index o_base+row*cols+col.
  function automatic logic [31:0] tile_addr(
    input logic [31:0] base,
    input logic [7:0]  row,
    input logic [7:0]  col,
    input logic [7:0]  cols,
    input logic        word_addr
  );
    logic [15:0] idx;
    begin
      idx = ({8'd0, row} * {8'd0, cols}) + {8'd0, col};
      if (word_addr)
        tile_addr = base + {14'd0, idx, 2'b00};
      else
        tile_addr = base + {16'd0, idx};
    end
  endfunction

  // Signed INT32 times an unsigned 31-bit multiplier. The product fits in
  // signed 64 bits: |acc| <= 2^31 and mult <= 2^31-1, so |product| < 2^62.
  // Shift 0 does not add a half. Otherwise magnitude, add 2^(shift-1),
  // logical shift, restore sign, then saturate to signed INT8.
  function automatic logic [7:0] requant_byte(
    input logic [31:0] acc_w,
    input logic [30:0] mult,
    input logic [5:0]  sh
  );
    logic signed [63:0] a_s;
    logic signed [63:0] m_s;
    logic signed [63:0] prod;
    logic [63:0] mag;
    logic [64:0] sum65;
    logic [64:0] quot65;
    logic        sat;
    begin
      a_s = {{32{acc_w[31]}}, acc_w};
      m_s = {{33{1'b0}}, mult};
      prod = a_s * m_s;
      if (sh == 6'd0) begin
        if (prod > 64'sd127)
          requant_byte = 8'h7F;
        else if (prod < -64'sd128)
          requant_byte = 8'h80;
        else
          requant_byte = prod[7:0];
      end else begin
        if (prod[63])
          mag = 64'(-prod);
        else
          mag = 64'(prod);
        sum65 = {1'b0, mag} + (65'd1 << (sh - 6'd1));
        quot65 = sum65 >> sh;
        // Magnitude 128 is INT8 -128 when negative, and saturates when positive.
        sat = (quot65[64] != 1'b0) || (quot65[63:0] > 64'd127);
        if (sat)
          requant_byte = prod[63] ? 8'h80 : 8'h7F;
        else if (prod[63])
          requant_byte = (~quot65[7:0]) + 8'd1;
        else
          requant_byte = quot65[7:0];
      end
    end
  endfunction

  assign fault_c = classify(op, m, n, k, acc_base, other_base, multiplier, shift);

  assign cmd_ready     = rst_n && (state == S_IDLE);
  assign resp_valid    = (state == S_RESP);
  assign status        = status_r;
  assign sp_req_valid  = rst_n && (state == S_REQ);
  assign sp_resp_ready = rst_n && (state == S_WAIT) && sp_resp_valid;
  assign sp_region     = sp_region_r;
  assign sp_addr       = sp_addr_r;
  assign sp_write      = sp_write_r;
  assign sp_wdata      = sp_wdata_r;
  assign sp_wstrb      = sp_wstrb_r;
  assign sp_nbytes     = sp_nbytes_r;

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state         <= S_IDLE;
      phase         <= PH_ACC;
      op_r          <= OP_ADD_BIAS;
      m_r           <= 8'd0;
      n_r           <= 8'd0;
      i_r           <= 8'd0;
      j_r           <= 8'd0;
      acc_base_r    <= 32'd0;
      other_base_r  <= 32'd0;
      mult_r        <= 31'd0;
      shift_r       <= 6'd0;
      acc_hold      <= 32'd0;
      status_r      <= ST_OK;
      sp_region_r   <= RGN_ACC;
      sp_addr_r     <= 32'd0;
      sp_write_r    <= 1'b0;
      sp_wdata_r    <= 64'd0;
      sp_wstrb_r    <= 8'd0;
      sp_nbytes_r   <= 4'd0;
    end else begin
      case (state)
        S_IDLE: begin
          if (cmd_valid) begin
            op_r         <= op;
            m_r          <= m[7:0];
            n_r          <= n[7:0];
            i_r          <= 8'd0;
            j_r          <= 8'd0;
            acc_base_r   <= acc_base;
            other_base_r <= other_base;
            mult_r       <= multiplier[30:0];
            shift_r      <= shift[5:0];
            status_r     <= fault_c;
            phase        <= PH_ACC;
            if (fault_c != ST_OK) begin
              state <= S_RESP;
            end else begin
              sp_region_r <= RGN_ACC;
              sp_addr_r   <= acc_base;
              sp_write_r  <= 1'b0;
              sp_wdata_r  <= 64'd0;
              sp_wstrb_r  <= 8'd0;
              sp_nbytes_r <= 4'd4;
              state       <= S_REQ;
            end
          end
        end

        S_REQ: begin
          if (sp_req_ready)
            state <= S_WAIT;
        end

        S_WAIT: begin
          if (sp_resp_valid) begin
            if (sp_error) begin
              status_r <= ST_INTERNAL;
              state    <= S_RESP;
            end else begin
              case (phase)
                PH_ACC: begin
                  acc_hold <= sp_rdata[31:0];
                  if (op_r == OP_ADD_BIAS) begin
                    phase       <= PH_BIAS;
                    sp_region_r <= RGN_W;
                    sp_addr_r   <= other_base_r + {22'd0, j_r, 2'b00};
                    sp_write_r  <= 1'b0;
                    sp_wdata_r  <= 64'd0;
                    sp_wstrb_r  <= 8'd0;
                    sp_nbytes_r <= 4'd4;
                    state       <= S_REQ;
                  end else if (op_r == OP_RELU) begin
                    phase       <= PH_WR;
                    sp_region_r <= RGN_ACC;
                    sp_addr_r   <= tile_addr(acc_base_r, i_r, j_r, n_r, 1'b1);
                    sp_write_r  <= 1'b1;
                    sp_wdata_r  <= {32'd0, sp_rdata[31] ? 32'd0 : sp_rdata[31:0]};
                    sp_wstrb_r  <= 8'h0F;
                    sp_nbytes_r <= 4'd4;
                    state       <= S_REQ;
                  end else if (op_r == OP_REQUANT) begin
                    phase       <= PH_WR;
                    sp_region_r <= RGN_O;
                    sp_addr_r   <= tile_addr(other_base_r, i_r, j_r, n_r, 1'b0);
                    sp_write_r  <= 1'b1;
                    sp_wdata_r  <= {56'd0, requant_byte(sp_rdata[31:0], mult_r, shift_r)};
                    sp_wstrb_r  <= 8'h01;
                    sp_nbytes_r <= 4'd1;
                    state       <= S_REQ;
                  end else begin
                    status_r <= ST_INTERNAL;
                    state    <= S_RESP;
                  end
                end

                PH_BIAS: begin
                  phase       <= PH_WR;
                  sp_region_r <= RGN_ACC;
                  sp_addr_r   <= tile_addr(acc_base_r, i_r, j_r, n_r, 1'b1);
                  sp_write_r  <= 1'b1;
                  sp_wdata_r  <= {32'd0, acc_hold + sp_rdata[31:0]};
                  sp_wstrb_r  <= 8'h0F;
                  sp_nbytes_r <= 4'd4;
                  state       <= S_REQ;
                end

                PH_WR: begin
                  if ((i_r == (m_r - 8'd1)) && (j_r == (n_r - 8'd1))) begin
                    status_r <= ST_OK;
                    state    <= S_RESP;
                  end else if (j_r == (n_r - 8'd1)) begin
                    i_r         <= i_r + 8'd1;
                    j_r         <= 8'd0;
                    phase       <= PH_ACC;
                    sp_region_r <= RGN_ACC;
                    sp_addr_r   <= tile_addr(acc_base_r, i_r + 8'd1, 8'd0, n_r, 1'b1);
                    sp_write_r  <= 1'b0;
                    sp_wdata_r  <= 64'd0;
                    sp_wstrb_r  <= 8'd0;
                    sp_nbytes_r <= 4'd4;
                    state       <= S_REQ;
                  end else begin
                    j_r         <= j_r + 8'd1;
                    phase       <= PH_ACC;
                    sp_region_r <= RGN_ACC;
                    sp_addr_r   <= tile_addr(acc_base_r, i_r, j_r + 8'd1, n_r, 1'b1);
                    sp_write_r  <= 1'b0;
                    sp_wdata_r  <= 64'd0;
                    sp_wstrb_r  <= 8'd0;
                    sp_nbytes_r <= 4'd4;
                    state       <= S_REQ;
                  end
                end

                default: begin
                  status_r <= ST_INTERNAL;
                  state    <= S_RESP;
                end
              endcase
            end
          end
        end

        S_RESP: begin
          if (resp_ready)
            state <= S_IDLE;
        end

        default: begin
          state <= S_IDLE;
        end
      endcase
    end
  end
endmodule

`default_nettype wire
