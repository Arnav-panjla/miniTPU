`default_nettype none

// One MATMUL or MATMUL_ACC. Validate, clear the array, buffer A and W,
// issue k+R+C-2 enabled steps into tpu_array, then write the active partials.
// Client 3 is tied off. This file is not a verification result.
module tpu_compute #(
  parameter int R       = 8,
  parameter int C       = 8,
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384
) (
  input  logic               clk,
  input  logic               rst_n,

  input  logic               cmd_valid,
  output logic               cmd_ready,
  input  logic [7:0]         op,
  input  logic [31:0]        a_base,
  input  logic [31:0]        w_base,
  input  logic [31:0]        c_base,
  input  logic [15:0]        m,
  input  logic [15:0]        n,
  input  logic [15:0]        k,
  output logic               resp_valid,
  input  logic               resp_ready,
  output logic [3:0]         status,
  output logic               perf_step,
  output logic               perf_stall,
  output logic [31:0]        perf_macs,

  output logic [3:0]         spad_req_valid,
  input  logic [3:0]         spad_req_ready,
  output logic [3:0][1:0]    spad_region,
  output logic [3:0][31:0]   spad_addr,
  output logic [3:0]         spad_write,
  output logic [3:0][63:0]   spad_wdata,
  output logic [3:0][7:0]    spad_wstrb,
  output logic [3:0][3:0]    spad_nbytes,
  input  logic [3:0]         spad_resp_valid,
  output logic [3:0]         spad_resp_ready,
  input  logic [3:0][63:0]   spad_rdata,
  input  logic [3:0]         spad_error
);
  import tpu_pkg::MAX_K;
  import tpu_pkg::ST_OK;
  import tpu_pkg::ST_BAD_FIELD;
  import tpu_pkg::ST_RANGE;
  import tpu_pkg::ST_ALIGN;
  import tpu_pkg::ST_INTERNAL;

  localparam int IW = (R <= 1) ? 1 : $clog2(R);
  localparam int JW = (C <= 1) ? 1 : $clog2(C);
  localparam logic [7:0] OP_MATMUL     = 8'h00;
  localparam logic [7:0] OP_MATMUL_ACC = 8'h01;

  typedef enum logic [3:0] {
    ST_IDLE     = 4'd0,
    ST_VALIDATE = 4'd1,
    ST_CLEAR    = 4'd2,
    ST_LOAD     = 4'd3,
    ST_RUN      = 4'd4,
    ST_WB_READ  = 4'd5,
    ST_WB_RCAP  = 4'd6,
    ST_WB_WRITE = 4'd7,
    ST_WB_WCAP  = 4'd8,
    ST_RESP     = 4'd9
  } st_e;

  st_e           state;
  logic [7:0]    op_q;
  logic [31:0]   a_base_q, w_base_q, c_base_q;
  logic [15:0]   m_q, n_q, k_q;
  logic          load_armed;
  logic [31:0]   issue_t, steps_q;
  logic [IW-1:0] wb_i;
  logic [JW-1:0] wb_j;
  logic [31:0]   acc_rd;

  logic              ld_start, ld_bytes_ready, ld_tile_ready, ld_fault;
  logic [1:0]        ld_req_valid, ld_req_ready, ld_resp_valid, ld_resp_ready;
  logic [1:0]        ld_write, ld_error;
  logic [1:0][1:0]   ld_region;
  logic [1:0][31:0]  ld_addr;
  logic [1:0][63:0]  ld_wdata, ld_rdata;
  logic [1:0][7:0]   ld_wstrb;
  logic [1:0][3:0]   ld_nbytes;
  logic [R*8-1:0]    raw_a;
  logic [R-1:0]      raw_a_mask;
  logic [C*8-1:0]    raw_w;
  logic [C-1:0]      raw_w_mask;
  logic [R*C*32-1:0] partial;
  logic              step_fire;
  logic              arr_clear;
  logic              wb_last;
  logic [31:0]       wb_word;
  logic [31:0]       wb_sum;
  logic [31:0]       wb_addr;
  wire [31:0]        part_w [0:R-1][0:C-1];

  generate
    if ((R < 1) || (C < 1) || (CAP_A < 1) || (CAP_W < 1) || (CAP_ACC < 1)) begin : g_bad_param
      initial $error("tpu_compute requires positive R, C, and capacities");
    end
  endgenerate

  function automatic logic span_out(
    input logic [31:0] base,
    input logic [47:0] len,
    input logic [31:0] cap
  );
    logic [48:0] end_w;
    logic [48:0] cap_w;
    begin
      end_w = {17'd0, base} + {1'b0, len};
      cap_w = {17'd0, cap};
      span_out = ({17'd0, base} >= cap_w) || (end_w > cap_w);
    end
  endfunction

  // Illegal op, then dimensions, then ACC alignment, then spans.
  // A failing command produces no scratchpad request and no array clear.
  function automatic logic [3:0] check_cmd(
    input logic [7:0]  op_i,
    input logic [31:0] a_i,
    input logic [31:0] w_i,
    input logic [31:0] c_i,
    input logic [15:0] m_i,
    input logic [15:0] n_i,
    input logic [15:0] k_i
  );
    logic [47:0] a_len;
    logic [47:0] w_len;
    logic [47:0] c_len;
    begin
      a_len = 48'(m_i) * 48'(k_i);
      w_len = 48'(k_i) * 48'(n_i);
      c_len = (48'(m_i) * 48'(n_i)) << 2;
      if ((op_i != OP_MATMUL) && (op_i != OP_MATMUL_ACC))
        check_cmd = 4'(ST_BAD_FIELD);
      else if ((m_i < 16'd1) || (32'(m_i) > 32'(R)) ||
               (n_i < 16'd1) || (32'(n_i) > 32'(C)) ||
               (k_i < 16'd1) || (k_i > 16'(MAX_K)))
        check_cmd = 4'(ST_RANGE);
      else if (c_i[1:0] != 2'b00)
        check_cmd = 4'(ST_ALIGN);
      else if (span_out(a_i, a_len, 32'(CAP_A)) ||
               span_out(w_i, w_len, 32'(CAP_W)) ||
               span_out(c_i, c_len, 32'(CAP_ACC)))
        check_cmd = 4'(ST_RANGE);
      else
        check_cmd = 4'(ST_OK);
    end
  endfunction

  assign cmd_ready = rst_n && (state == ST_IDLE) && !resp_valid;
  assign ld_start = (state == ST_LOAD) && !load_armed;
  assign step_fire = (state == ST_RUN) && ld_bytes_ready && (issue_t < steps_q);
  assign perf_step = step_fire;
  assign perf_stall = (state == ST_LOAD) || ((state == ST_RUN) && !step_fire);
  // ADR-0001 schedules operand p at PE(i,j) on step p+i+j.
  always_comb begin
    perf_macs = 32'd0;
    for (int i = 0; i < R; i++) begin
      for (int j = 0; j < C; j++) begin
        if (step_fire && (i < int'(m_q)) && (j < int'(n_q)) &&
            (issue_t >= 32'(i+j)) && ((issue_t - 32'(i+j)) < 32'(k_q)))
          perf_macs = perf_macs + 32'd1;
      end
    end
  end
  assign arr_clear = (state == ST_CLEAR);
  assign wb_last = ((32'(wb_i) + 32'd1) == 32'(m_q)) &&
                   ((32'(wb_j) + 32'd1) == 32'(n_q));
  // The ACC span was checked with a widened sum before any beat.
  assign wb_addr = c_base_q + (((32'(wb_i) * 32'(n_q)) + 32'(wb_j)) << 2);
  assign wb_sum = acc_rd + wb_word;

  genvar gi, gj;
  generate
    for (gi = 0; gi < R; gi = gi + 1) begin : g_pi
      for (gj = 0; gj < C; gj = gj + 1) begin : g_pj
        assign part_w[gi][gj] = partial[((gi * C) + gj) * 32 +: 32];
      end
    end
  endgenerate

  always_comb begin
    integer ii;
    integer jj;
    wb_word = '0;
    for (ii = 0; ii < R; ii = ii + 1) begin
      for (jj = 0; jj < C; jj = jj + 1) begin
        if ((ii == integer'(wb_i)) && (jj == integer'(wb_j)))
          wb_word = part_w[ii][jj];
      end
    end
  end

  always_comb begin
    spad_req_valid = '0;
    spad_region = '0;
    spad_addr = '0;
    spad_write = '0;
    spad_wdata = '0;
    spad_wstrb = '0;
    spad_nbytes = '0;
    spad_resp_ready = '0;

    spad_req_valid[0] = ld_req_valid[0];
    spad_req_valid[1] = ld_req_valid[1];
    spad_region[0] = ld_region[0];
    spad_region[1] = ld_region[1];
    spad_addr[0] = ld_addr[0];
    spad_addr[1] = ld_addr[1];
    spad_write[0] = ld_write[0];
    spad_write[1] = ld_write[1];
    spad_wdata[0] = ld_wdata[0];
    spad_wdata[1] = ld_wdata[1];
    spad_wstrb[0] = ld_wstrb[0];
    spad_wstrb[1] = ld_wstrb[1];
    spad_nbytes[0] = ld_nbytes[0];
    spad_nbytes[1] = ld_nbytes[1];
    spad_resp_ready[0] = ld_resp_ready[0];
    spad_resp_ready[1] = ld_resp_ready[1];

    spad_region[2] = 2'd2;
    spad_addr[2] = wb_addr;
    spad_req_valid[2] = (state == ST_WB_READ) || (state == ST_WB_WRITE);
    spad_write[2] = (state == ST_WB_WRITE);
    spad_wdata[2] = (op_q == OP_MATMUL_ACC) ? {32'd0, wb_sum} : {32'd0, wb_word};
    spad_wstrb[2] = (state == ST_WB_WRITE) ? 8'h0F : 8'h00;
    spad_nbytes[2] = spad_req_valid[2] ? 4'd4 : 4'd0;
    spad_resp_ready[2] = ((state == ST_WB_RCAP) || (state == ST_WB_WCAP)) &&
                         spad_resp_valid[2];

    // Client 3 is not a compute master. No ready feedback into this tie-off.
    spad_req_valid[3] = 1'b0;
    spad_region[3] = 2'd0;
    spad_addr[3] = '0;
    spad_write[3] = 1'b0;
    spad_wdata[3] = '0;
    spad_wstrb[3] = '0;
    spad_nbytes[3] = '0;
    spad_resp_ready[3] = 1'b0;
  end

  assign ld_req_ready = spad_req_ready[1:0];
  assign ld_resp_valid = spad_resp_valid[1:0];
  assign ld_rdata = spad_rdata[1:0];
  assign ld_error = spad_error[1:0];

  tpu_tile_loader #(.R(R), .C(C)) u_loader (
    .clk        (clk),
    .rst_n      (rst_n),
    .start      (ld_start),
    .a_base     (a_base_q),
    .w_base     (w_base_q),
    .m          (m_q),
    .n          (n_q),
    .k          (k_q),
    .req_valid  (ld_req_valid),
    .req_ready  (ld_req_ready),
    .region     (ld_region),
    .addr       (ld_addr),
    .write      (ld_write),
    .wdata      (ld_wdata),
    .wstrb      (ld_wstrb),
    .nbytes     (ld_nbytes),
    .resp_valid (ld_resp_valid),
    .resp_ready (ld_resp_ready),
    .rdata      (ld_rdata),
    .error      (ld_error),
    .issue_t    (issue_t),
    .bytes_ready(ld_bytes_ready),
    .tile_ready (ld_tile_ready),
    .fault      (ld_fault),
    .raw_a      (raw_a),
    .raw_a_mask (raw_a_mask),
    .raw_w      (raw_w),
    .raw_w_mask (raw_w_mask)
  );

  // Same ports run_tile drives. Skew stays inside tpu_array.
  tpu_array #(.R(R), .C(C)) u_array (
    .clk       (clk),
    .rst_n     (rst_n),
    .clear     (arr_clear),
    .step      (step_fire),
    .raw_a     (raw_a),
    .raw_a_mask(raw_a_mask),
    .raw_w     (raw_w),
    .raw_w_mask(raw_w_mask),
    .partial   (partial)
  );

  always_ff @(posedge clk) begin
    logic [3:0] dec;
    if (!rst_n) begin
      state <= ST_IDLE;
      op_q <= '0;
      a_base_q <= '0;
      w_base_q <= '0;
      c_base_q <= '0;
      m_q <= '0;
      n_q <= '0;
      k_q <= '0;
      load_armed <= 1'b0;
      issue_t <= '0;
      steps_q <= '0;
      wb_i <= '0;
      wb_j <= '0;
      acc_rd <= '0;
      resp_valid <= 1'b0;
      status <= 4'(ST_OK);
    end else begin
      case (state)
        ST_IDLE: begin
          if (cmd_valid && cmd_ready) begin
            op_q <= op;
            a_base_q <= a_base;
            w_base_q <= w_base;
            c_base_q <= c_base;
            m_q <= m;
            n_q <= n;
            k_q <= k;
            state <= ST_VALIDATE;
          end
        end
        ST_VALIDATE: begin
          dec = check_cmd(op_q, a_base_q, w_base_q, c_base_q, m_q, n_q, k_q);
          if (dec != 4'(ST_OK)) begin
            status <= dec;
            resp_valid <= 1'b1;
            state <= ST_RESP;
          end else begin
            steps_q <= 32'(k_q) + 32'(R) + 32'(C) - 32'd2;
            issue_t <= '0;
            load_armed <= 1'b0;
            state <= ST_CLEAR;
          end
        end
        ST_CLEAR: begin
          state <= ST_LOAD;
        end
        ST_LOAD: begin
          // The first cycle only arms the loader. tile_ready may still
          // describe the previous tile until start clears it.
          if (!load_armed) begin
            load_armed <= 1'b1;
          end else if (ld_fault) begin
            status <= 4'(ST_INTERNAL);
            resp_valid <= 1'b1;
            state <= ST_RESP;
          end else if (ld_tile_ready) begin
            issue_t <= '0;
            state <= ST_RUN;
          end
        end
        ST_RUN: begin
          if (ld_fault) begin
            status <= 4'(ST_INTERNAL);
            resp_valid <= 1'b1;
            state <= ST_RESP;
          end else if (step_fire) begin
            if ((issue_t + 32'd1) == steps_q) begin
              wb_i <= '0;
              wb_j <= '0;
              state <= (op_q == OP_MATMUL_ACC) ? ST_WB_READ : ST_WB_WRITE;
            end else begin
              issue_t <= issue_t + 32'd1;
            end
          end
        end
        ST_WB_READ: begin
          if (spad_req_valid[2] && spad_req_ready[2])
            state <= ST_WB_RCAP;
        end
        ST_WB_RCAP: begin
          if (spad_resp_valid[2]) begin
            if (spad_error[2]) begin
              status <= 4'(ST_INTERNAL);
              resp_valid <= 1'b1;
              state <= ST_RESP;
            end else begin
              acc_rd <= spad_rdata[2][31:0];
              state <= ST_WB_WRITE;
            end
          end
        end
        ST_WB_WRITE: begin
          if (spad_req_valid[2] && spad_req_ready[2])
            state <= ST_WB_WCAP;
        end
        ST_WB_WCAP: begin
          if (spad_resp_valid[2]) begin
            if (spad_error[2]) begin
              status <= 4'(ST_INTERNAL);
              resp_valid <= 1'b1;
              state <= ST_RESP;
            end else if (wb_last) begin
              status <= 4'(ST_OK);
              resp_valid <= 1'b1;
              state <= ST_RESP;
            end else begin
              if ((16'(wb_j) + 16'd1) < n_q)
                wb_j <= JW'(wb_j + JW'(1));
              else begin
                wb_j <= '0;
                wb_i <= IW'(wb_i + IW'(1));
              end
              state <= (op_q == OP_MATMUL_ACC) ? ST_WB_READ : ST_WB_WRITE;
            end
          end
        end
        ST_RESP: begin
          if (resp_ready) begin
            resp_valid <= 1'b0;
            state <= ST_IDLE;
          end
        end
        default: begin
          resp_valid <= 1'b0;
          state <= ST_IDLE;
        end
      endcase
    end
  end
endmodule

`default_nettype wire
