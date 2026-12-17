`default_nettype none

// Buffers one A tile and one W tile, then presents the tpu_array raw feed.
// Injection index t is owned by tpu_compute. This block does not skew:
// tpu_array already delays row i by i steps and column j by j steps.
// A byte A[i][t] lives at a_base+i*k+t. W[t][j] lives at w_base+t*n+j.
// This file is an implementation of that schedule. It is not a verification result.
module tpu_tile_loader #(
  parameter int R = 8,
  parameter int C = 8
) (
  input  logic             clk,
  input  logic             rst_n,
  input  logic             start,
  input  logic [31:0]      a_base,
  input  logic [31:0]      w_base,
  input  logic [15:0]      m,
  input  logic [15:0]      n,
  input  logic [15:0]      k,

  output logic [1:0]       req_valid,
  input  logic [1:0]       req_ready,
  output logic [1:0][1:0]  region,
  output logic [1:0][31:0] addr,
  output logic [1:0]       write,
  output logic [1:0][63:0] wdata,
  output logic [1:0][7:0]  wstrb,
  output logic [1:0][3:0]  nbytes,
  input  logic [1:0]       resp_valid,
  output logic [1:0]       resp_ready,
  input  logic [1:0][63:0] rdata,
  input  logic [1:0]       error,

  input  logic [31:0]      issue_t,
  output logic             bytes_ready,
  output logic             tile_ready,
  output logic             fault,
  output logic [R*8-1:0]   raw_a,
  output logic [R-1:0]     raw_a_mask,
  output logic [C*8-1:0]   raw_w,
  output logic [C-1:0]     raw_w_mask
);
  import tpu_pkg::MAX_K;

  localparam int AW = (R <= 1) ? 1 : $clog2(R);
  localparam int CW = (C <= 1) ? 1 : $clog2(C);

  typedef enum logic [1:0] {
    CL_IDLE = 2'd0,
    CL_REQ  = 2'd1,
    CL_CAP  = 2'd2
  } cl_e;

  logic [7:0] a_buf [0:R-1][0:MAX_K-1];
  logic [7:0] w_buf [0:MAX_K-1][0:C-1];

  cl_e         a_st, w_st;
  logic [31:0] a_base_q, w_base_q;
  logic [15:0] m_q, n_q, k_q;
  logic [AW-1:0] a_row;
  logic [7:0]  a_col;
  logic [31:0] a_got;
  logic        a_done;
  logic [7:0]  w_t;
  logic [CW-1:0] w_j;
  logic [31:0] w_got;
  logic        w_done;

  logic [3:0]  a_chunk, w_chunk;
  logic [31:0] a_addr_w, w_addr_w;
  logic [31:0] a_need, w_need;

  generate
    if ((R < 1) || (C < 1)) begin : g_bad_dim
      initial $error("tpu_tile_loader R and C must be positive");
    end
  endgenerate

  // nbytes of the beat that starts at cursor and stays inside this row.
  function automatic logic [3:0] beat_nbytes(
    input logic [15:0] limit,
    input logic [15:0] cursor
  );
    logic [16:0] remain;
    begin
      remain = {1'b0, limit} - {1'b0, cursor};
      if ((remain == 17'd0) || remain[16])
        beat_nbytes = 4'd0;
      else if (remain >= 17'd8)
        beat_nbytes = 4'd8;
      else
        beat_nbytes = 4'(remain[3:0]);
    end
  endfunction

  assign a_chunk = beat_nbytes(k_q, 16'(a_col));
  assign w_chunk = beat_nbytes(n_q, 16'(w_j));
  // Validation already rejected a span that does not fit in the region.
  assign a_addr_w = a_base_q + (32'(a_row) * 32'(k_q)) + 32'(a_col);
  assign w_addr_w = w_base_q + (32'(w_t) * 32'(n_q)) + 32'(w_j);

  // req_valid does not depend on req_ready. Client 3 is not a port here.
  always_comb begin
    req_valid = '0;
    region = '0;
    addr = '0;
    write = '0;
    wdata = '0;
    wstrb = '0;
    nbytes = '0;
    resp_ready = '0;

    region[0] = 2'd0;
    region[1] = 2'd1;
    addr[0] = a_addr_w;
    addr[1] = w_addr_w;

    req_valid[0] = (a_st == CL_REQ) && (a_chunk != 4'd0) && !fault;
    nbytes[0] = a_chunk;
    resp_ready[0] = (a_st == CL_CAP) && resp_valid[0];

    req_valid[1] = (w_st == CL_REQ) && (w_chunk != 4'd0) && !fault;
    nbytes[1] = w_chunk;
    resp_ready[1] = (w_st == CL_CAP) && resp_valid[1];
  end

  assign tile_ready = a_done && w_done && !fault;

  // Whole tile first: bytes_ready stays low until both buffers are complete.
  // After that, index t still waits if its own bytes are missing, and the
  // tail t >= k needs no bytes. A stall here is not an enabled step.
  always_comb begin
    a_need = '0;
    w_need = '0;
    bytes_ready = 1'b0;
    if (a_done && w_done && !fault) begin
      if (issue_t >= 32'(k_q))
        bytes_ready = 1'b1;
      else begin
        a_need = (32'(m_q) - 32'd1) * 32'(k_q) + issue_t + 32'd1;
        w_need = (issue_t + 32'd1) * 32'(n_q);
        bytes_ready = (a_got >= a_need) && (w_got >= w_need);
      end
    end
  end

  always_comb begin
    integer i;
    integer j;
    integer t_ix;
    integer a_lin;
    integer w_lin;
    raw_a = '0;
    raw_a_mask = '0;
    raw_w = '0;
    raw_w_mask = '0;
    t_ix = integer'(issue_t);
    for (i = 0; i < R; i = i + 1) begin
      a_lin = i * integer'(k_q) + t_ix;
      if (!fault && (issue_t < 32'(k_q)) && (i < integer'(m_q)) &&
          (a_got > 32'(a_lin)) && (t_ix >= 0) && (t_ix < MAX_K)) begin
        raw_a[i*8 +: 8] = a_buf[i][t_ix];
        raw_a_mask[i] = 1'b1;
      end
    end
    for (j = 0; j < C; j = j + 1) begin
      w_lin = t_ix * integer'(n_q) + j;
      if (!fault && (issue_t < 32'(k_q)) && (j < integer'(n_q)) &&
          (w_got > 32'(w_lin)) && (t_ix >= 0) && (t_ix < MAX_K)) begin
        raw_w[j*8 +: 8] = w_buf[t_ix][j];
        raw_w_mask[j] = 1'b1;
      end
    end
  end

  always_ff @(posedge clk) begin
    integer lane;
    integer ix;
    logic [15:0] a_col_next;
    logic [15:0] w_j_next;
    if (!rst_n) begin
      a_st <= CL_IDLE;
      w_st <= CL_IDLE;
      a_base_q <= '0;
      w_base_q <= '0;
      m_q <= '0;
      n_q <= '0;
      k_q <= '0;
      a_row <= '0;
      a_col <= '0;
      a_got <= '0;
      a_done <= 1'b0;
      w_t <= '0;
      w_j <= '0;
      w_got <= '0;
      w_done <= 1'b0;
      fault <= 1'b0;
    end else if (start && (a_st == CL_IDLE) && (w_st == CL_IDLE)) begin
      a_base_q <= a_base;
      w_base_q <= w_base;
      m_q <= m;
      n_q <= n;
      k_q <= k;
      a_row <= '0;
      a_col <= '0;
      a_got <= '0;
      a_done <= 1'b0;
      w_t <= '0;
      w_j <= '0;
      w_got <= '0;
      w_done <= 1'b0;
      fault <= 1'b0;
      a_st <= CL_REQ;
      w_st <= CL_REQ;
    end else begin
      case (a_st)
        CL_REQ: begin
          if (fault || (a_chunk == 4'd0)) begin
            if (a_chunk == 4'd0)
              fault <= 1'b1;
            a_st <= CL_IDLE;
          end else if (req_valid[0] && req_ready[0]) begin
            a_st <= CL_CAP;
          end
        end
        CL_CAP: begin
          if (resp_valid[0]) begin
            if (error[0] || fault) begin
              if (error[0])
                fault <= 1'b1;
              a_st <= CL_IDLE;
            end else begin
              for (lane = 0; lane < 8; lane = lane + 1) begin
                if (lane < integer'(a_chunk)) begin
                  ix = integer'(a_col) + lane;
                  if ((integer'(a_row) < R) && (ix >= 0) && (ix < MAX_K))
                    a_buf[a_row][ix] <= rdata[0][lane*8 +: 8];
                end
              end
              a_got <= a_got + 32'(a_chunk);
              a_col_next = 16'(a_col) + 16'(a_chunk);
              if (a_col_next >= k_q) begin
                a_col <= '0;
                if ((16'(a_row) + 16'd1) >= m_q) begin
                  a_done <= 1'b1;
                  a_st <= CL_IDLE;
                end else begin
                  a_row <= AW'(a_row + AW'(1));
                  a_st <= CL_REQ;
                end
              end else begin
                a_col <= a_col_next[7:0];
                a_st <= CL_REQ;
              end
            end
          end
        end
        default: a_st <= CL_IDLE;
      endcase

      case (w_st)
        CL_REQ: begin
          if (fault || (w_chunk == 4'd0)) begin
            if (w_chunk == 4'd0)
              fault <= 1'b1;
            w_st <= CL_IDLE;
          end else if (req_valid[1] && req_ready[1]) begin
            w_st <= CL_CAP;
          end
        end
        CL_CAP: begin
          if (resp_valid[1]) begin
            if (error[1] || fault) begin
              if (error[1])
                fault <= 1'b1;
              w_st <= CL_IDLE;
            end else begin
              for (lane = 0; lane < 8; lane = lane + 1) begin
                if (lane < integer'(w_chunk)) begin
                  ix = integer'(w_j) + lane;
                  if ((integer'(w_t) < MAX_K) && (ix >= 0) && (ix < C))
                    w_buf[w_t][ix] <= rdata[1][lane*8 +: 8];
                end
              end
              w_got <= w_got + 32'(w_chunk);
              w_j_next = 16'(w_j) + 16'(w_chunk);
              if (w_j_next >= n_q) begin
                w_j <= '0;
                if ((16'(w_t) + 16'd1) >= k_q) begin
                  w_done <= 1'b1;
                  w_st <= CL_IDLE;
                end else begin
                  w_t <= w_t + 8'd1;
                  w_st <= CL_REQ;
                end
              end else begin
                w_j <= CW'(w_j_next);
                w_st <= CL_REQ;
              end
            end
          end
        end
        default: w_st <= CL_IDLE;
      endcase
    end
  end
endmodule

`default_nettype wire
