`default_nettype none

// Instruction sequencer. One instruction retires only after its engine
// responds. Compute, vector, and DMA commands do not overlap. This file
// is an implementation of ADR-0006. It is not a verification result.
//
// imem_rdata is the little-endian pack() record: opcode, flags, m, n, k, x, y.
// Instruction fields follow sw/assembler/encode.py. REQUANT x is the ACC
// byte offset and y is the O byte offset. This block has no CSR scale port,
// so the vector multiplier and shift it issues are 0.
module tpu_seq #(
  parameter int R       = 8,
  parameter int C       = 8,
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384,
  parameter int CAP_O   = 16384
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              start,
  input  logic [8:0]        program_length,
  output logic [7:0]        imem_addr,
  input  logic [127:0]      imem_rdata,

  output logic              busy,
  output logic              perf_retire,
  output logic              perf_dma_wait,
  output logic              done,
  output logic              error,
  output logic [7:0]        fault_code,
  output logic [8:0]        fault_pc,

  output logic              cmp_cmd_valid,
  input  logic              cmp_cmd_ready,
  output logic [7:0]        cmp_op,
  output logic [31:0]       cmp_a_base,
  output logic [31:0]       cmp_w_base,
  output logic [31:0]       cmp_c_base,
  output logic [15:0]       cmp_m,
  output logic [15:0]       cmp_n,
  output logic [15:0]       cmp_k,
  input  logic              cmp_resp_valid,
  output logic              cmp_resp_ready,
  input  logic [3:0]        cmp_status,

  output logic              vec_cmd_valid,
  input  logic              vec_cmd_ready,
  output logic [1:0]        vec_op,
  output logic [15:0]       vec_m,
  output logic [15:0]       vec_n,
  output logic [15:0]       vec_k,
  output logic [31:0]       vec_acc_base,
  output logic [31:0]       vec_other_base,
  output logic [31:0]       vec_multiplier,
  output logic [31:0]       vec_shift,
  input  logic              vec_resp_valid,
  output logic              vec_resp_ready,
  input  logic [7:0]        vec_status,

  output logic              dma_cmd_valid,
  input  logic              dma_cmd_ready,
  output logic              dma_store,
  output logic [1:0]        dma_region,
  output logic [31:0]       dma_ext_addr,
  output logic [31:0]       dma_local,
  output logic [31:0]       dma_nbytes,
  input  logic              dma_resp_valid,
  output logic              dma_resp_ready,
  input  logic [7:0]        dma_status
);
  import tpu_pkg::MAX_K;
  import tpu_pkg::OP_LOAD;
  import tpu_pkg::OP_STORE;
  import tpu_pkg::OP_MATMUL;
  import tpu_pkg::OP_MATMUL_ACC;
  import tpu_pkg::OP_ADD_BIAS;
  import tpu_pkg::OP_RELU;
  import tpu_pkg::OP_REQUANT;
  import tpu_pkg::OP_SYNC;
  import tpu_pkg::OP_HALT;
  import tpu_pkg::ST_OK;
  import tpu_pkg::ST_BAD_OPCODE;
  import tpu_pkg::ST_BAD_FIELD;
  import tpu_pkg::ST_RANGE;
  import tpu_pkg::ST_ALIGN;
  import tpu_pkg::ST_INTERNAL;

  localparam logic [2:0] S_IDLE  = 3'd0;
  localparam logic [2:0] S_FETCH = 3'd1;
  localparam logic [2:0] S_EXEC  = 3'd2;
  localparam logic [2:0] S_ISSUE = 3'd3;
  localparam logic [2:0] S_WAIT  = 3'd4;
  localparam logic [2:0] S_SYNC  = 3'd5;

  localparam logic [1:0] ENG_NONE = 2'd0;
  localparam logic [1:0] ENG_CMP  = 2'd1;
  localparam logic [1:0] ENG_VEC  = 2'd2;
  localparam logic [1:0] ENG_DMA  = 2'd3;

  localparam logic [7:0] CMP_MATMUL     = 8'h00;
  localparam logic [7:0] CMP_MATMUL_ACC = 8'h01;
  localparam logic [1:0] VEC_ADD_BIAS   = 2'd0;
  localparam logic [1:0] VEC_RELU       = 2'd1;
  localparam logic [1:0] VEC_REQUANT    = 2'd2;

  logic [2:0]  state;
  logic [8:0]  pc;
  logic [8:0]  plen_q;
  logic [1:0]  eng_q;
  logic [7:0]  cmp_op_q;
  logic [1:0]  vec_op_q;
  logic        dma_store_q;
  logic [1:0]  dma_region_q;
  logic [31:0] a_q, b_q, c_q;
  logic [31:0] dma_ext_q, dma_local_q, dma_nbytes_q;
  logic [15:0] m_q, n_q, k_q;

  logic [7:0]  op_w, fl_w;
  logic [15:0] m_w, n_w, k_w;
  logic [31:0] x_w, y_w;
  logic [7:0]  dec_code;
  logic        ready_i, resp_i;
  logic [7:0]  st_i;
  logic        length_ok;

  generate
    if ((R < 1) || (C < 1) || (CAP_A < 1) || (CAP_W < 1) ||
        (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_param
      initial $error("tpu_seq requires positive R, C, and capacities");
    end
  endgenerate

  assign op_w = imem_rdata[7:0];
  assign fl_w = imem_rdata[15:8];
  assign m_w  = imem_rdata[31:16];
  assign n_w  = imem_rdata[47:32];
  assign k_w  = imem_rdata[63:48];
  assign x_w  = imem_rdata[95:64];
  assign y_w  = imem_rdata[127:96];

  // PC is stable through S_FETCH, so rdata sampled in S_EXEC matches it.
  assign imem_addr = pc[7:0];
  assign perf_retire = ((state == S_EXEC) && (dec_code == 8'(ST_OK)) && (op_w == OP_HALT)) ||
                       (state == S_SYNC) ||
                       ((((state == S_ISSUE) && ready_i) || (state == S_WAIT)) &&
                        resp_i && (st_i == 8'(ST_OK)));
  assign perf_dma_wait = (eng_q == ENG_DMA) && ((state == S_ISSUE) || (state == S_WAIT));
  assign busy = (state != S_IDLE);
  assign length_ok = (program_length >= 9'd1) && (program_length <= 9'd256);

  assign cmp_cmd_valid  = (state == S_ISSUE) && (eng_q == ENG_CMP);
  assign cmp_op         = cmp_op_q;
  assign cmp_a_base     = a_q;
  assign cmp_w_base     = b_q;
  assign cmp_c_base     = c_q;
  assign cmp_m          = m_q;
  assign cmp_n          = n_q;
  assign cmp_k          = k_q;
  assign cmp_resp_ready = (eng_q == ENG_CMP) &&
                          ((state == S_ISSUE) || (state == S_WAIT));

  assign vec_cmd_valid   = (state == S_ISSUE) && (eng_q == ENG_VEC);
  assign vec_op          = vec_op_q;
  assign vec_m           = m_q;
  assign vec_n           = n_q;
  assign vec_k           = k_q;
  assign vec_acc_base    = a_q;
  assign vec_other_base  = b_q;
  assign vec_multiplier  = 32'd0;
  assign vec_shift       = 32'd0;
  assign vec_resp_ready  = (eng_q == ENG_VEC) &&
                           ((state == S_ISSUE) || (state == S_WAIT));

  assign dma_cmd_valid  = (state == S_ISSUE) && (eng_q == ENG_DMA);
  assign dma_store      = dma_store_q;
  assign dma_region     = dma_region_q;
  assign dma_ext_addr   = dma_ext_q;
  assign dma_local      = dma_local_q;
  assign dma_nbytes     = dma_nbytes_q;
  assign dma_resp_ready = (eng_q == ENG_DMA) &&
                          ((state == S_ISSUE) || (state == S_WAIT));

  function automatic logic span32(
    input logic [31:0] base,
    input logic [31:0] len,
    input logic [31:0] cap
  );
    logic [32:0] end_w;
    begin
      end_w = {1'b0, base} + {1'b0, len};
      span32 = ({1'b0, base} >= {1'b0, cap}) || (end_w > {1'b0, cap});
    end
  endfunction

  function automatic logic span48(
    input logic [31:0] base,
    input logic [47:0] len,
    input logic [31:0] cap
  );
    logic [48:0] end_w;
    begin
      end_w = {17'd0, base} + {1'b0, len};
      span48 = ({17'd0, base} >= {17'd0, cap}) || (end_w > {17'd0, cap});
    end
  endfunction

  function automatic logic [31:0] region_cap(input logic [1:0] region);
    begin
      case (region)
        2'd0: region_cap = 32'(CAP_A);
        2'd1: region_cap = 32'(CAP_W);
        2'd2: region_cap = 32'(CAP_ACC);
        default: region_cap = 32'(CAP_O);
      endcase
    end
  endfunction

  // First failing check wins. OK is 0. Called before any cmd_valid.
  function automatic logic [7:0] classify(
    input logic [7:0]  op_i,
    input logic [7:0]  fl_i,
    input logic [15:0] m_i,
    input logic [15:0] n_i,
    input logic [15:0] k_i,
    input logic [31:0] x_i,
    input logic [31:0] y_i
  );
    logic [47:0] a_len, w_len, c_len;
    logic [31:0] elems, acc_len, bias_len;
    begin
      classify = 8'(ST_OK);
      case (op_i)
        OP_HALT, OP_SYNC: begin
          if ((fl_i != 8'd0) || (m_i != 16'd0) || (n_i != 16'd0) ||
              (k_i != 16'd0) || (x_i != 32'd0) || (y_i != 32'd0))
            classify = 8'(ST_BAD_FIELD);
        end
        OP_MATMUL, OP_MATMUL_ACC: begin
          a_len = 48'(m_i) * 48'(k_i);
          w_len = 48'(k_i) * 48'(n_i);
          c_len = (48'(m_i) * 48'(n_i)) << 2;
          if (fl_i != 8'd0)
            classify = 8'(ST_BAD_FIELD);
          else if ((32'(m_i) < 32'd1) || (32'(m_i) > 32'(R)) ||
                   (32'(n_i) < 32'd1) || (32'(n_i) > 32'(C)) ||
                   (32'(k_i) < 32'd1) || (32'(k_i) > 32'(MAX_K)))
            classify = 8'(ST_RANGE);
          else if (y_i[1:0] != 2'b00)
            classify = 8'(ST_ALIGN);
          else if (span48({16'd0, x_i[15:0]}, a_len, 32'(CAP_A)) ||
                   span48({16'd0, x_i[31:16]}, w_len, 32'(CAP_W)) ||
                   span48(y_i, c_len, 32'(CAP_ACC)))
            classify = 8'(ST_RANGE);
        end
        OP_LOAD, OP_STORE: begin
          if (fl_i[7:2] != 6'd0)
            classify = 8'(ST_BAD_FIELD);
          else if (k_i != 16'd0)
            classify = 8'(ST_BAD_FIELD);
          else if ({n_i, m_i} == 32'd0)
            classify = 8'(ST_BAD_FIELD);
          else if (span32(y_i, {n_i, m_i}, region_cap(fl_i[1:0])))
            classify = 8'(ST_RANGE);
        end
        OP_ADD_BIAS, OP_RELU, OP_REQUANT: begin
          if (fl_i != 8'd0)
            classify = 8'(ST_BAD_FIELD);
          else if (k_i != 16'd0)
            classify = 8'(ST_BAD_FIELD);
          else if ((op_i == OP_RELU) && (y_i != 32'd0))
            classify = 8'(ST_BAD_FIELD);
          else if ((m_i < 16'd1) || (m_i > 16'd255) ||
                   (n_i < 16'd1) || (n_i > 16'd255))
            classify = 8'(ST_RANGE);
          else if (x_i[1:0] != 2'b00)
            classify = 8'(ST_ALIGN);
          else if ((op_i == OP_ADD_BIAS) && (y_i[1:0] != 2'b00))
            classify = 8'(ST_ALIGN);
          else begin
            elems = 32'(m_i) * 32'(n_i);
            acc_len = {elems[29:0], 2'b00};
            bias_len = {14'd0, n_i, 2'b00};
            if (span32(x_i, acc_len, 32'(CAP_ACC)))
              classify = 8'(ST_RANGE);
            else if ((op_i == OP_ADD_BIAS) &&
                     span32(y_i, bias_len, 32'(CAP_W)))
              classify = 8'(ST_RANGE);
            else if ((op_i == OP_REQUANT) &&
                     span32(y_i, elems, 32'(CAP_O)))
              classify = 8'(ST_RANGE);
          end
        end
        default: classify = 8'(ST_BAD_OPCODE);
      endcase
    end
  endfunction

  function automatic logic [7:0] host_status(input logic [7:0] st);
    begin
      if (st <= 8'(ST_INTERNAL))
        host_status = st;
      else
        host_status = 8'(ST_INTERNAL);
    end
  endfunction

  assign dec_code = classify(op_w, fl_w, m_w, n_w, k_w, x_w, y_w);

  always_comb begin
    ready_i = 1'b0;
    resp_i  = 1'b0;
    st_i    = 8'(ST_INTERNAL);
    case (eng_q)
      ENG_CMP: begin
        ready_i = cmp_cmd_ready;
        resp_i  = cmp_resp_valid;
        st_i    = {4'd0, cmp_status};
      end
      ENG_VEC: begin
        ready_i = vec_cmd_ready;
        resp_i  = vec_resp_valid;
        st_i    = vec_status;
      end
      ENG_DMA: begin
        ready_i = dma_cmd_ready;
        resp_i  = dma_resp_valid;
        st_i    = dma_status;
      end
      default: begin
        ready_i = 1'b0;
        resp_i  = 1'b0;
        st_i    = 8'(ST_INTERNAL);
      end
    endcase
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state        <= S_IDLE;
      pc           <= '0;
      plen_q       <= '0;
      eng_q        <= ENG_NONE;
      done         <= 1'b0;
      error        <= 1'b0;
      fault_code   <= '0;
      fault_pc     <= '0;
      cmp_op_q     <= '0;
      vec_op_q     <= '0;
      dma_store_q  <= 1'b0;
      dma_region_q <= '0;
      a_q          <= '0;
      b_q          <= '0;
      c_q          <= '0;
      dma_ext_q    <= '0;
      dma_local_q  <= '0;
      dma_nbytes_q <= '0;
      m_q          <= '0;
      n_q          <= '0;
      k_q          <= '0;
    end else begin
      case (state)
        S_IDLE: begin
          if (start && length_ok) begin
            plen_q     <= program_length;
            pc         <= '0;
            eng_q      <= ENG_NONE;
            done       <= 1'b0;
            error      <= 1'b0;
            fault_code <= 8'(ST_OK);
            fault_pc   <= '0;
            state      <= S_FETCH;
          end
        end
        S_FETCH: begin
          if (pc == plen_q) begin
            fault_code <= 8'(ST_BAD_FIELD);
            fault_pc   <= pc;
            error      <= 1'b1;
            done       <= 1'b0;
            eng_q      <= ENG_NONE;
            state      <= S_IDLE;
          end else begin
            state <= S_EXEC;
          end
        end
        S_EXEC: begin
          if (dec_code != 8'(ST_OK)) begin
            fault_code <= dec_code;
            fault_pc   <= pc;
            error      <= 1'b1;
            done       <= 1'b0;
            eng_q      <= ENG_NONE;
            state      <= S_IDLE;
          end else if (op_w == OP_HALT) begin
            done    <= 1'b1;
            error   <= 1'b0;
            eng_q   <= ENG_NONE;
            state   <= S_IDLE;
          end else if (op_w == OP_SYNC) begin
            eng_q <= ENG_NONE;
            state <= S_SYNC;
          end else begin
            m_q <= m_w;
            n_q <= n_w;
            k_q <= k_w;
            if ((op_w == OP_MATMUL) || (op_w == OP_MATMUL_ACC)) begin
              eng_q    <= ENG_CMP;
              cmp_op_q <= (op_w == OP_MATMUL) ? CMP_MATMUL : CMP_MATMUL_ACC;
              a_q      <= {16'd0, x_w[15:0]};
              b_q      <= {16'd0, x_w[31:16]};
              c_q      <= y_w;
            end else if ((op_w == OP_ADD_BIAS) || (op_w == OP_RELU) ||
                         (op_w == OP_REQUANT)) begin
              eng_q    <= ENG_VEC;
              a_q      <= x_w;
              b_q      <= y_w;
              c_q      <= '0;
              if (op_w == OP_ADD_BIAS)
                vec_op_q <= VEC_ADD_BIAS;
              else if (op_w == OP_RELU)
                vec_op_q <= VEC_RELU;
              else
                vec_op_q <= VEC_REQUANT;
            end else begin
              eng_q        <= ENG_DMA;
              dma_store_q  <= (op_w == OP_STORE);
              dma_region_q <= fl_w[1:0];
              dma_ext_q    <= x_w;
              dma_local_q  <= y_w;
              dma_nbytes_q <= {n_w, m_w};
            end
            state <= S_ISSUE;
          end
        end
        S_SYNC: begin
          pc    <= pc + 9'd1;
          state <= S_FETCH;
        end
        S_ISSUE: begin
          if (ready_i) begin
            if (resp_i) begin
              if (st_i == 8'(ST_OK)) begin
                pc    <= pc + 9'd1;
                eng_q <= ENG_NONE;
                state <= S_FETCH;
              end else begin
                fault_code <= host_status(st_i);
                fault_pc   <= pc;
                error      <= 1'b1;
                done       <= 1'b0;
                eng_q      <= ENG_NONE;
                state      <= S_IDLE;
              end
            end else begin
              state <= S_WAIT;
            end
          end
        end
        S_WAIT: begin
          if (resp_i) begin
            if (st_i == 8'(ST_OK)) begin
              pc    <= pc + 9'd1;
              eng_q <= ENG_NONE;
              state <= S_FETCH;
            end else begin
              fault_code <= host_status(st_i);
              fault_pc   <= pc;
              error      <= 1'b1;
              done       <= 1'b0;
              eng_q      <= ENG_NONE;
              state      <= S_IDLE;
            end
          end
        end
        default: begin
          fault_code <= 8'(ST_INTERNAL);
          fault_pc   <= pc;
          error      <= 1'b1;
          done       <= 1'b0;
          eng_q      <= ENG_NONE;
          state      <= S_IDLE;
        end
      endcase
    end
  end
endmodule

`default_nettype wire
