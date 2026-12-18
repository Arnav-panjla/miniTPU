`default_nettype none

// G2.4 wiring of one scratchpad, tpu_compute, and tpu_vec.
// Four scratchpad clients. No fifth client. Not a verification result.
module tpu_g24_top #(
  parameter int R       = 8,
  parameter int C       = 8,
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384,
  parameter int CAP_O   = 16384
) (
  input  logic         clk,
  input  logic         rst_n,

  input  logic         cmp_cmd_valid,
  output logic         cmp_cmd_ready,
  input  logic [7:0]   cmp_op,
  input  logic [31:0]  cmp_a_base,
  input  logic [31:0]  cmp_w_base,
  input  logic [31:0]  cmp_c_base,
  input  logic [15:0]  cmp_m,
  input  logic [15:0]  cmp_n,
  input  logic [15:0]  cmp_k,
  output logic         cmp_resp_valid,
  input  logic         cmp_resp_ready,
  output logic [3:0]   cmp_status,

  input  logic         vec_cmd_valid,
  output logic         vec_cmd_ready,
  input  logic [1:0]   vec_op,
  input  logic [15:0]  vec_m,
  input  logic [15:0]  vec_n,
  input  logic [15:0]  vec_k,
  input  logic [31:0]  vec_acc_base,
  input  logic [31:0]  vec_other_base,
  input  logic [31:0]  vec_multiplier,
  input  logic [31:0]  vec_shift,
  output logic         vec_resp_valid,
  input  logic         vec_resp_ready,
  output logic [7:0]   vec_status,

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
  output logic         c3_error,

  output logic [31:0]  conflict_cycles,
  output logic [31:0]  wait_cycles,
  output logic [31:0]  bank_conflict_cycles
);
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

  // Set on the client-2 accept edge. The scratchpad response is registered
  // and is visible the next cycle, after request valid has already fallen.
  logic c2_vec_owner;

  // Client 3 of compute is tied off inside that module. Read the pins so
  // the bundle is not dropped, and do not connect them to the scratchpad.
  logic unused_cmp3;

  generate
    if ((R < 1) || (C < 1) || (CAP_A < 1) || (CAP_W < 1) ||
        (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_param
      initial $error("tpu_g24_top requires positive R, C, and capacities");
    end
  endgenerate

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
    .perf_step       (),
    .perf_stall      (),
    .perf_macs       (),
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
    .cmd_valid     (vec_cmd_valid),
    .cmd_ready     (vec_cmd_ready),
    .op            (vec_op),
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

  // Client 2 request: vector while its request valid is high, else compute.
  // The testbench must not issue both commands at the same time.
  assign spad_req_valid[2] = vec_sp_req_valid ? 1'b1 : cmp_req_valid[2];
  assign spad_region[2]    = vec_sp_req_valid ? vec_sp_region : cmp_region[2];
  assign spad_addr[2]      = vec_sp_req_valid ? vec_sp_addr   : cmp_addr[2];
  assign spad_write[2]     = vec_sp_req_valid ? vec_sp_write  : cmp_write[2];
  assign spad_wdata[2]     = vec_sp_req_valid ? vec_sp_wdata  : cmp_wdata[2];
  assign spad_wstrb[2]     = vec_sp_req_valid ? vec_sp_wstrb  : cmp_wstrb[2];
  assign spad_nbytes[2]    = vec_sp_req_valid ? vec_sp_nbytes : cmp_nbytes[2];

  assign vec_sp_req_ready = vec_sp_req_valid ? spad_req_ready[2] : 1'b0;
  assign cmp_req_ready[2] = vec_sp_req_valid ? 1'b0 : spad_req_ready[2];

  always_ff @(posedge clk) begin
    if (!rst_n)
      c2_vec_owner <= 1'b0;
    else if (spad_req_valid[2] && spad_req_ready[2])
      c2_vec_owner <= vec_sp_req_valid;
  end

  assign vec_sp_resp_valid    = c2_vec_owner && spad_resp_valid[2];
  assign vec_sp_rdata         = c2_vec_owner ? spad_rdata[2] : '0;
  assign vec_sp_error         = c2_vec_owner && spad_error[2];
  assign cmp_sp_resp_valid[2] = !c2_vec_owner && spad_resp_valid[2];
  assign cmp_rdata[2]         = c2_vec_owner ? '0 : spad_rdata[2];
  assign cmp_error[2]         = !c2_vec_owner && spad_error[2];
  assign spad_resp_ready[2]   = c2_vec_owner ? vec_sp_resp_ready
                                             : cmp_sp_resp_ready[2];

  // Client 3 is the scalar host port. Same c3_* names as tpu_g2_top.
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
    .conflict_cycles     (conflict_cycles),
    .wait_cycles         (wait_cycles),
    .bank_conflict_cycles(bank_conflict_cycles)
  );
endmodule

`default_nettype wire
