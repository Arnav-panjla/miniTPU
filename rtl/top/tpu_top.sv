`default_nettype none

// G3.4 wiring of one scratchpad, tpu_compute, tpu_vec, tpu_seq, tpu_csr,
// and tpu_dma_adapter. Four scratchpad clients. Not a verification result.
// Not the 13 by 259 flagship.
module tpu_top #(
  parameter int R       = 8,
  parameter int C       = 8,
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384,
  parameter int CAP_O   = 16384
) (
  input  logic         clk,
  input  logic         rst_n,

  input  logic [31:0]  s_axi_awaddr,
  input  logic [2:0]   s_axi_awprot,
  input  logic         s_axi_awvalid,
  output logic         s_axi_awready,
  input  logic [31:0]  s_axi_wdata,
  input  logic [3:0]   s_axi_wstrb,
  input  logic         s_axi_wvalid,
  output logic         s_axi_wready,
  output logic [1:0]   s_axi_bresp,
  output logic         s_axi_bvalid,
  input  logic         s_axi_bready,
  input  logic [31:0]  s_axi_araddr,
  input  logic [2:0]   s_axi_arprot,
  input  logic         s_axi_arvalid,
  output logic         s_axi_arready,
  output logic [31:0]  s_axi_rdata,
  output logic [1:0]   s_axi_rresp,
  output logic         s_axi_rvalid,
  input  logic         s_axi_rready,

  output logic         m_axi_arid,
  output logic [31:0]  m_axi_araddr,
  output logic [7:0]   m_axi_arlen,
  output logic [2:0]   m_axi_arsize,
  output logic [1:0]   m_axi_arburst,
  output logic         m_axi_arvalid,
  input  logic         m_axi_arready,
  input  logic         m_axi_rid,
  input  logic [63:0]  m_axi_rdata,
  input  logic [1:0]   m_axi_rresp,
  input  logic         m_axi_rlast,
  input  logic         m_axi_rvalid,
  output logic         m_axi_rready,
  output logic         m_axi_awid,
  output logic [31:0]  m_axi_awaddr,
  output logic [7:0]   m_axi_awlen,
  output logic [2:0]   m_axi_awsize,
  output logic [1:0]   m_axi_awburst,
  output logic         m_axi_awvalid,
  input  logic         m_axi_awready,
  output logic [63:0]  m_axi_wdata,
  output logic [7:0]   m_axi_wstrb,
  output logic         m_axi_wlast,
  output logic         m_axi_wvalid,
  input  logic         m_axi_wready,
  input  logic         m_axi_bid,
  input  logic [1:0]   m_axi_bresp,
  input  logic         m_axi_bvalid,
  output logic         m_axi_bready,

  output logic         irq,

  input  logic         c3_req_valid,
  output logic         c3_req_ready,
  input  logic [1:0]   c3_region,
  input  logic [31:0]  c3_addr,
  input  logic         c3_write,
  input  logic [63:0]  c3_wdata,
  input  logic [7:0]   c3_wstrb,
  input  logic [3:0]   c3_nbytes,
  output logic         c3_resp_valid,
  input  logic         c3_resp_ready,
  output logic [63:0]  c3_rdata,
  output logic         c3_error
);
  localparam logic [1:0] C2_CMP      = 2'd0;
  localparam logic [1:0] C2_VEC      = 2'd1;
  localparam logic [1:0] C2_DMA      = 2'd2;
  localparam logic [1:0] VEC_REQUANT = 2'd2;

  logic              csr_start;
  logic [8:0]        csr_program_length;
  logic [30:0]       csr_req_mult;
  logic [5:0]        csr_req_shift;
  logic              seq_busy;
  logic perf_retire, perf_dma_wait, perf_step, perf_stall;
  logic [31:0] perf_macs;
  logic [8:0][63:0] ctr_delta;
  always_comb begin
    ctr_delta = '0;
    ctr_delta[0] = 64'(seq_busy);
    ctr_delta[1] = 64'(perf_retire);
    ctr_delta[2] = 64'(perf_macs);
    ctr_delta[3] = 64'(perf_macs);
    ctr_delta[4] = (m_axi_rvalid && m_axi_rready) ? 64'd8 : 64'd0;
    for (int b = 0; b < 8; b++)
      if (m_axi_wvalid && m_axi_wready && m_axi_wstrb[b])
        ctr_delta[5] = ctr_delta[5] + 64'd1;
    ctr_delta[6] = 64'(perf_step);
    ctr_delta[7] = 64'(perf_dma_wait);
    ctr_delta[8] = 64'(perf_stall);
  end
  logic              seq_done;
  logic              seq_error;
  logic [7:0]        seq_fault_code;
  logic [8:0]        seq_fault_pc;
  logic [7:0]        seq_imem_addr;
  logic [127:0]      csr_imem_rdata;

  logic              cmp_cmd_valid;
  logic              cmp_cmd_ready;
  logic [7:0]        cmp_op;
  logic [31:0]       cmp_a_base;
  logic [31:0]       cmp_w_base;
  logic [31:0]       cmp_c_base;
  logic [15:0]       cmp_m;
  logic [15:0]       cmp_n;
  logic [15:0]       cmp_k;
  logic              cmp_resp_valid;
  logic              cmp_resp_ready;
  logic [3:0]        cmp_status;

  logic              seq_vec_cmd_valid;
  logic              vec_cmd_ready;
  logic [1:0]        seq_vec_op;
  logic [15:0]       vec_m;
  logic [15:0]       vec_n;
  logic [15:0]       vec_k;
  logic [31:0]       vec_acc_base;
  logic [31:0]       vec_other_base;
  logic              vec_resp_valid;
  logic              vec_resp_ready;
  logic [7:0]        vec_status;
  logic [31:0]       vec_multiplier;
  logic [31:0]       vec_shift;

  logic              dma_cmd_valid;
  logic              dma_cmd_ready;
  logic              dma_store;
  logic [1:0]        dma_region;
  logic [31:0]       dma_ext_addr;
  logic [31:0]       dma_local;
  logic [31:0]       dma_nbytes;
  logic              dma_resp_valid;
  logic              dma_resp_ready;
  logic [7:0]        dma_status;

  logic [3:0]        cmp_req_valid;
  logic [3:0]        cmp_req_ready;
  logic [3:0][1:0]   cmp_region;
  logic [3:0][31:0]  cmp_addr;
  logic [3:0]        cmp_write;
  logic [3:0][63:0]  cmp_wdata;
  logic [3:0][7:0]   cmp_wstrb;
  logic [3:0][3:0]   cmp_nbytes;
  logic [3:0]        cmp_sp_resp_valid;
  logic [3:0]        cmp_sp_resp_ready;
  logic [3:0][63:0]  cmp_rdata;
  logic [3:0]        cmp_error;

  logic              vec_sp_req_valid;
  logic              vec_sp_req_ready;
  logic [1:0]        vec_sp_region;
  logic [31:0]       vec_sp_addr;
  logic              vec_sp_write;
  logic [63:0]       vec_sp_wdata;
  logic [7:0]        vec_sp_wstrb;
  logic [3:0]        vec_sp_nbytes;
  logic              vec_sp_resp_valid;
  logic              vec_sp_resp_ready;
  logic [63:0]       vec_sp_rdata;
  logic              vec_sp_error;

  logic              dma_sp_req_valid;
  logic              dma_sp_req_ready;
  logic [1:0]        dma_sp_region;
  logic [31:0]       dma_sp_addr;
  logic              dma_sp_write;
  logic [63:0]       dma_sp_wdata;
  logic [7:0]        dma_sp_wstrb;
  logic [3:0]        dma_sp_nbytes;
  logic              dma_sp_resp_valid;
  logic              dma_sp_resp_ready;
  logic [63:0]       dma_sp_rdata;
  logic              dma_sp_error;

  logic [3:0]        spad_req_valid;
  logic [3:0]        spad_req_ready;
  logic [3:0][1:0]   spad_region;
  logic [3:0][31:0]  spad_addr;
  logic [3:0]        spad_write;
  logic [3:0][63:0]  spad_wdata;
  logic [3:0][7:0]   spad_wstrb;
  logic [3:0][3:0]   spad_nbytes;
  logic [3:0]        spad_resp_valid;
  logic [3:0]        spad_resp_ready;
  logic [3:0][63:0]  spad_rdata;
  logic [3:0]        spad_error;

  // Captured on the client-2 accept edge. The scratchpad response is
  // registered and is visible the next cycle, after request valid has fallen.
  logic [1:0] c2_sel;
  logic [1:0] c2_owner;

  // Sequencer scale pins are driven 0 and are not the vector command.
  // Compute client 3 stays off this scratchpad. Scratchpad counters are
  // not ports of this top and are not CSR events.
  /* verilator lint_off UNUSEDSIGNAL */
  logic [31:0] seq_vec_multiplier;
  logic [31:0] seq_vec_shift;
  logic        unused_cmp3;
  logic [31:0] spad_conflict_cycles;
  logic [31:0] spad_wait_cycles;
  logic [31:0] spad_bank_conflict_cycles;
  /* verilator lint_on UNUSEDSIGNAL */

  generate
    if ((R < 1) || (C < 1) || (CAP_A < 1) || (CAP_W < 1) ||
        (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_param
      initial $error("tpu_top requires positive R, C, and capacities");
    end
  endgenerate

  // vec_op 2 is REQUANT. Any other engine opcode drives scale 0.
  assign vec_multiplier = (seq_vec_op == VEC_REQUANT) ? {1'b0, csr_req_mult}
                                                      : 32'd0;
  assign vec_shift      = (seq_vec_op == VEC_REQUANT) ? {26'd0, csr_req_shift}
                                                      : 32'd0;

  tpu_csr #(
    .R      (R),
    .C      (C),
    .CAP_A  (CAP_A),
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC),
    .CAP_O  (CAP_O)
  ) u_csr (
    .clk            (clk),
    .rst_n          (rst_n),
    .s_axi_awaddr   (s_axi_awaddr),
    .s_axi_awprot   (s_axi_awprot),
    .s_axi_awvalid  (s_axi_awvalid),
    .s_axi_awready  (s_axi_awready),
    .s_axi_wdata    (s_axi_wdata),
    .s_axi_wstrb    (s_axi_wstrb),
    .s_axi_wvalid   (s_axi_wvalid),
    .s_axi_wready   (s_axi_wready),
    .s_axi_bresp    (s_axi_bresp),
    .s_axi_bvalid   (s_axi_bvalid),
    .s_axi_bready   (s_axi_bready),
    .s_axi_araddr   (s_axi_araddr),
    .s_axi_arprot   (s_axi_arprot),
    .s_axi_arvalid  (s_axi_arvalid),
    .s_axi_arready  (s_axi_arready),
    .s_axi_rdata    (s_axi_rdata),
    .s_axi_rresp    (s_axi_rresp),
    .s_axi_rvalid   (s_axi_rvalid),
    .s_axi_rready   (s_axi_rready),
    .start          (csr_start),
    .program_length (csr_program_length),
    .req_mult       (csr_req_mult),
    .req_shift      (csr_req_shift),
    .busy           (seq_busy),
    .done           (seq_done),
    .error          (seq_error),
    .fault_code     (seq_fault_code),
    .fault_pc       (seq_fault_pc),
    .imem_addr      (seq_imem_addr),
    .imem_rdata     (csr_imem_rdata),
    .ctr_delta      (ctr_delta),
    .irq            (irq)
  );

  tpu_seq #(
    .R      (R),
    .C      (C),
    .CAP_A  (CAP_A),
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC),
    .CAP_O  (CAP_O)
  ) u_seq (
    .clk            (clk),
    .rst_n          (rst_n),
    .start          (csr_start),
    .program_length (csr_program_length),
    .imem_addr      (seq_imem_addr),
    .imem_rdata     (csr_imem_rdata),
    .busy           (seq_busy),
    .perf_retire    (perf_retire),
    .perf_dma_wait  (perf_dma_wait),
    .done           (seq_done),
    .error          (seq_error),
    .fault_code     (seq_fault_code),
    .fault_pc       (seq_fault_pc),
    .cmp_cmd_valid  (cmp_cmd_valid),
    .cmp_cmd_ready  (cmp_cmd_ready),
    .cmp_op         (cmp_op),
    .cmp_a_base     (cmp_a_base),
    .cmp_w_base     (cmp_w_base),
    .cmp_c_base     (cmp_c_base),
    .cmp_m          (cmp_m),
    .cmp_n          (cmp_n),
    .cmp_k          (cmp_k),
    .cmp_resp_valid (cmp_resp_valid),
    .cmp_resp_ready (cmp_resp_ready),
    .cmp_status     (cmp_status),
    .vec_cmd_valid  (seq_vec_cmd_valid),
    .vec_cmd_ready  (vec_cmd_ready),
    .vec_op         (seq_vec_op),
    .vec_m          (vec_m),
    .vec_n          (vec_n),
    .vec_k          (vec_k),
    .vec_acc_base   (vec_acc_base),
    .vec_other_base (vec_other_base),
    .vec_multiplier (seq_vec_multiplier),
    .vec_shift      (seq_vec_shift),
    .vec_resp_valid (vec_resp_valid),
    .vec_resp_ready (vec_resp_ready),
    .vec_status     (vec_status),
    .dma_cmd_valid  (dma_cmd_valid),
    .dma_cmd_ready  (dma_cmd_ready),
    .dma_store      (dma_store),
    .dma_region     (dma_region),
    .dma_ext_addr   (dma_ext_addr),
    .dma_local      (dma_local),
    .dma_nbytes     (dma_nbytes),
    .dma_resp_valid (dma_resp_valid),
    .dma_resp_ready (dma_resp_ready),
    .dma_status     (dma_status)
  );

  tpu_compute #(
    .R      (R),
    .C      (C),
    .CAP_A  (CAP_A),
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC)
  ) u_compute (
    .clk             (clk),
    .rst_n           (rst_n),
    .cmd_valid       (cmp_cmd_valid),
    .cmd_ready       (cmp_cmd_ready),
    .op              (cmp_op),
    .a_base          (cmp_a_base),
    .w_base          (cmp_w_base),
    .c_base          (cmp_c_base),
    .m               (cmp_m),
    .n               (cmp_n),
    .k               (cmp_k),
    .resp_valid      (cmp_resp_valid),
    .resp_ready      (cmp_resp_ready),
    .status          (cmp_status),
    .perf_step       (perf_step),
    .perf_stall      (perf_stall),
    .perf_macs       (perf_macs),
    .spad_req_valid  (cmp_req_valid),
    .spad_req_ready  (cmp_req_ready),
    .spad_region     (cmp_region),
    .spad_addr       (cmp_addr),
    .spad_write      (cmp_write),
    .spad_wdata      (cmp_wdata),
    .spad_wstrb      (cmp_wstrb),
    .spad_nbytes     (cmp_nbytes),
    .spad_resp_valid (cmp_sp_resp_valid),
    .spad_resp_ready (cmp_sp_resp_ready),
    .spad_rdata      (cmp_rdata),
    .spad_error      (cmp_error)
  );

  tpu_vec #(
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC),
    .CAP_O  (CAP_O)
  ) u_vec (
    .clk           (clk),
    .rst_n         (rst_n),
    .cmd_valid     (seq_vec_cmd_valid),
    .cmd_ready     (vec_cmd_ready),
    .op            (seq_vec_op),
    .m             (vec_m),
    .n             (vec_n),
    .k             (vec_k),
    .acc_base      (vec_acc_base),
    .other_base    (vec_other_base),
    .multiplier    (vec_multiplier),
    .shift         (vec_shift),
    .resp_ready    (vec_resp_ready),
    .resp_valid    (vec_resp_valid),
    .status        (vec_status),
    .sp_req_valid  (vec_sp_req_valid),
    .sp_req_ready  (vec_sp_req_ready),
    .sp_region     (vec_sp_region),
    .sp_addr       (vec_sp_addr),
    .sp_write      (vec_sp_write),
    .sp_wdata      (vec_sp_wdata),
    .sp_wstrb      (vec_sp_wstrb),
    .sp_nbytes     (vec_sp_nbytes),
    .sp_resp_valid (vec_sp_resp_valid),
    .sp_resp_ready (vec_sp_resp_ready),
    .sp_rdata      (vec_sp_rdata),
    .sp_error      (vec_sp_error)
  );

  tpu_dma_adapter #(
    .CAP_A  (CAP_A),
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC),
    .CAP_O  (CAP_O)
  ) u_dma (
    .clk           (clk),
    .rst_n         (rst_n),
    .dma_cmd_valid (dma_cmd_valid),
    .dma_cmd_ready (dma_cmd_ready),
    .dma_store     (dma_store),
    .dma_region    (dma_region),
    .dma_ext_addr  (dma_ext_addr),
    .dma_local     (dma_local),
    .dma_nbytes    (dma_nbytes),
    .dma_resp_valid(dma_resp_valid),
    .dma_resp_ready(dma_resp_ready),
    .dma_status    (dma_status),
    .sp_req_valid  (dma_sp_req_valid),
    .sp_req_ready  (dma_sp_req_ready),
    .sp_region     (dma_sp_region),
    .sp_addr       (dma_sp_addr),
    .sp_write      (dma_sp_write),
    .sp_wdata      (dma_sp_wdata),
    .sp_wstrb      (dma_sp_wstrb),
    .sp_nbytes     (dma_sp_nbytes),
    .sp_resp_valid (dma_sp_resp_valid),
    .sp_resp_ready (dma_sp_resp_ready),
    .sp_rdata      (dma_sp_rdata),
    .sp_error      (dma_sp_error),
    .m_axi_arid    (m_axi_arid),
    .m_axi_araddr  (m_axi_araddr),
    .m_axi_arlen   (m_axi_arlen),
    .m_axi_arsize  (m_axi_arsize),
    .m_axi_arburst (m_axi_arburst),
    .m_axi_arvalid (m_axi_arvalid),
    .m_axi_arready (m_axi_arready),
    .m_axi_rid     (m_axi_rid),
    .m_axi_rdata   (m_axi_rdata),
    .m_axi_rresp   (m_axi_rresp),
    .m_axi_rlast   (m_axi_rlast),
    .m_axi_rvalid  (m_axi_rvalid),
    .m_axi_rready  (m_axi_rready),
    .m_axi_awid    (m_axi_awid),
    .m_axi_awaddr  (m_axi_awaddr),
    .m_axi_awlen   (m_axi_awlen),
    .m_axi_awsize  (m_axi_awsize),
    .m_axi_awburst (m_axi_awburst),
    .m_axi_awvalid (m_axi_awvalid),
    .m_axi_awready (m_axi_awready),
    .m_axi_wdata   (m_axi_wdata),
    .m_axi_wstrb   (m_axi_wstrb),
    .m_axi_wlast   (m_axi_wlast),
    .m_axi_wvalid  (m_axi_wvalid),
    .m_axi_wready  (m_axi_wready),
    .m_axi_bid     (m_axi_bid),
    .m_axi_bresp   (m_axi_bresp),
    .m_axi_bvalid  (m_axi_bvalid),
    .m_axi_bready  (m_axi_bready)
  );

  // Clients 0 and 1 are compute A and W. No mux.
  assign spad_req_valid[0]  = cmp_req_valid[0];
  assign spad_req_valid[1]  = cmp_req_valid[1];
  assign spad_region[0]     = cmp_region[0];
  assign spad_region[1]     = cmp_region[1];
  assign spad_addr[0]       = cmp_addr[0];
  assign spad_addr[1]       = cmp_addr[1];
  assign spad_write[0]      = cmp_write[0];
  assign spad_write[1]      = cmp_write[1];
  assign spad_wdata[0]      = cmp_wdata[0];
  assign spad_wdata[1]      = cmp_wdata[1];
  assign spad_wstrb[0]      = cmp_wstrb[0];
  assign spad_wstrb[1]      = cmp_wstrb[1];
  assign spad_nbytes[0]     = cmp_nbytes[0];
  assign spad_nbytes[1]     = cmp_nbytes[1];
  assign spad_resp_ready[0] = cmp_sp_resp_ready[0];
  assign spad_resp_ready[1] = cmp_sp_resp_ready[1];

  assign cmp_req_ready[0]     = spad_req_ready[0];
  assign cmp_req_ready[1]     = spad_req_ready[1];
  assign cmp_sp_resp_valid[0] = spad_resp_valid[0];
  assign cmp_sp_resp_valid[1] = spad_resp_valid[1];
  assign cmp_rdata[0]         = spad_rdata[0];
  assign cmp_rdata[1]         = spad_rdata[1];
  assign cmp_error[0]         = spad_error[0];
  assign cmp_error[1]         = spad_error[1];

  // Client 2 request: DMA, else vector, else compute client 2.
  // The sequencer does not overlap those engines.
  assign c2_sel = dma_sp_req_valid ? C2_DMA :
                  vec_sp_req_valid ? C2_VEC :
                                     C2_CMP;

  assign spad_req_valid[2] = (c2_sel == C2_CMP) ? cmp_req_valid[2] : 1'b1;
  assign spad_region[2]    = (c2_sel == C2_DMA) ? dma_sp_region :
                             (c2_sel == C2_VEC) ? vec_sp_region :
                                                  cmp_region[2];
  assign spad_addr[2]      = (c2_sel == C2_DMA) ? dma_sp_addr :
                             (c2_sel == C2_VEC) ? vec_sp_addr :
                                                  cmp_addr[2];
  assign spad_write[2]     = (c2_sel == C2_DMA) ? dma_sp_write :
                             (c2_sel == C2_VEC) ? vec_sp_write :
                                                  cmp_write[2];
  assign spad_wdata[2]     = (c2_sel == C2_DMA) ? dma_sp_wdata :
                             (c2_sel == C2_VEC) ? vec_sp_wdata :
                                                  cmp_wdata[2];
  assign spad_wstrb[2]     = (c2_sel == C2_DMA) ? dma_sp_wstrb :
                             (c2_sel == C2_VEC) ? vec_sp_wstrb :
                                                  cmp_wstrb[2];
  assign spad_nbytes[2]    = (c2_sel == C2_DMA) ? dma_sp_nbytes :
                             (c2_sel == C2_VEC) ? vec_sp_nbytes :
                                                  cmp_nbytes[2];

  assign dma_sp_req_ready = (c2_sel == C2_DMA) ? spad_req_ready[2] : 1'b0;
  assign vec_sp_req_ready = (c2_sel == C2_VEC) ? spad_req_ready[2] : 1'b0;
  assign cmp_req_ready[2] = (c2_sel == C2_CMP) ? spad_req_ready[2] : 1'b0;

  always_ff @(posedge clk) begin
    if (!rst_n)
      c2_owner <= C2_CMP;
    else if (spad_req_valid[2] && spad_req_ready[2])
      c2_owner <= c2_sel;
  end

  assign dma_sp_resp_valid    = (c2_owner == C2_DMA) && spad_resp_valid[2];
  assign vec_sp_resp_valid    = (c2_owner == C2_VEC) && spad_resp_valid[2];
  assign cmp_sp_resp_valid[2] = (c2_owner == C2_CMP) && spad_resp_valid[2];
  assign dma_sp_rdata         = (c2_owner == C2_DMA) ? spad_rdata[2] : '0;
  assign vec_sp_rdata         = (c2_owner == C2_VEC) ? spad_rdata[2] : '0;
  assign cmp_rdata[2]         = (c2_owner == C2_CMP) ? spad_rdata[2] : '0;
  assign dma_sp_error         = (c2_owner == C2_DMA) && spad_error[2];
  assign vec_sp_error         = (c2_owner == C2_VEC) && spad_error[2];
  assign cmp_error[2]         = (c2_owner == C2_CMP) && spad_error[2];
  assign spad_resp_ready[2]   = (c2_owner == C2_DMA) ? dma_sp_resp_ready :
                                (c2_owner == C2_VEC) ? vec_sp_resp_ready :
                                                       cmp_sp_resp_ready[2];

  // Client 3 is the scalar host port. Same c3_* names as tpu_g24_top.
  assign spad_req_valid[3]  = c3_req_valid;
  assign spad_region[3]     = c3_region;
  assign spad_addr[3]       = c3_addr;
  assign spad_write[3]      = c3_write;
  assign spad_wdata[3]      = c3_wdata;
  assign spad_wstrb[3]      = c3_wstrb;
  assign spad_nbytes[3]     = c3_nbytes;
  assign spad_resp_ready[3] = c3_resp_ready;
  assign c3_req_ready       = spad_req_ready[3];
  assign c3_resp_valid      = spad_resp_valid[3];
  assign c3_rdata           = spad_rdata[3];
  assign c3_error           = spad_error[3];

  // Compute client 3 stays off the scratchpad. Ready is tied to 0.
  assign cmp_req_ready[3]     = 1'b0;
  assign cmp_sp_resp_valid[3] = 1'b0;
  assign cmp_rdata[3]         = '0;
  assign cmp_error[3]         = 1'b0;

  assign unused_cmp3 = cmp_req_valid[3]
    | (|cmp_region[3])
    | (|cmp_addr[3])
    | cmp_write[3]
    | (|cmp_wdata[3])
    | (|cmp_wstrb[3])
    | (|cmp_nbytes[3])
    | cmp_sp_resp_ready[3];

  tpu_spad #(
    .CAP_A  (CAP_A),
    .CAP_W  (CAP_W),
    .CAP_ACC(CAP_ACC),
    .CAP_O  (CAP_O)
  ) u_spad (
    .clk                 (clk),
    .rst_n               (rst_n),
    .req_valid           (spad_req_valid),
    .req_ready           (spad_req_ready),
    .region              (spad_region),
    .addr                (spad_addr),
    .write               (spad_write),
    .wdata               (spad_wdata),
    .wstrb               (spad_wstrb),
    .nbytes              (spad_nbytes),
    .resp_valid          (spad_resp_valid),
    .resp_ready          (spad_resp_ready),
    .rdata               (spad_rdata),
    .error               (spad_error),
    .conflict_cycles     (spad_conflict_cycles),
    .wait_cycles         (spad_wait_cycles),
    .bank_conflict_cycles(spad_bank_conflict_cycles)
  );
endmodule

`default_nettype wire
