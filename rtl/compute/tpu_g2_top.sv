`default_nettype none

// Scratchpad plus compute. Clients 0..2 belong to tpu_compute.
// Client 3 is the testbench port. No vector unit in this top.
// This file is not a verification result.
module tpu_g2_top #(
  parameter int R       = 8,
  parameter int C       = 8,
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384,
  parameter int CAP_O   = 16384
) (
  input  logic         clk,
  input  logic         rst_n,

  input  logic         cmd_valid,
  output logic         cmd_ready,
  input  logic [7:0]   op,
  input  logic [31:0]  a_base,
  input  logic [31:0]  w_base,
  input  logic [31:0]  c_base,
  input  logic [15:0]  m,
  input  logic [15:0]  n,
  input  logic [15:0]  k,
  output logic         resp_valid,
  input  logic         resp_ready,
  output logic [3:0]   status,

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
  logic [3:0]         cmp_req_valid;
  logic [3:0]         cmp_req_ready;
  logic [3:0][1:0]    cmp_region;
  logic [3:0][31:0]   cmp_addr;
  logic [3:0]         cmp_write;
  logic [3:0][63:0]   cmp_wdata;
  logic [3:0][7:0]    cmp_wstrb;
  logic [3:0][3:0]    cmp_nbytes;
  logic [3:0]         cmp_resp_valid;
  logic [3:0]         cmp_resp_ready;
  logic [3:0][63:0]   cmp_rdata;
  logic [3:0]         cmp_error;

  logic [3:0]         spad_req_valid;
  logic [3:0]         spad_req_ready;
  logic [3:0][1:0]    spad_region;
  logic [3:0][31:0]   spad_addr;
  logic [3:0]         spad_write;
  logic [3:0][63:0]   spad_wdata;
  logic [3:0][7:0]    spad_wstrb;
  logic [3:0][3:0]    spad_nbytes;
  logic [3:0]         spad_resp_valid;
  logic [3:0]         spad_resp_ready;
  logic [3:0][63:0]   spad_rdata;
  logic [3:0]         spad_error;

  generate
    if ((CAP_A < 1) || (CAP_W < 1) || (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_cap
      initial $error("tpu_g2_top capacities must be positive");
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
    .cmd_valid       (cmd_valid),
    .cmd_ready       (cmd_ready),
    .op              (op),
    .a_base          (a_base),
    .w_base          (w_base),
    .c_base          (c_base),
    .m               (m),
    .n               (n),
    .k               (k),
    .resp_valid      (resp_valid),
    .resp_ready      (resp_ready),
    .status          (status),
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
    .spad_resp_valid (cmp_resp_valid),
    .spad_resp_ready (cmp_resp_ready),
    .spad_rdata      (cmp_rdata),
    .spad_error      (cmp_error)
  );

  // Clients 0..2 come from compute. Client 3 is the scalar testbench port.
  assign spad_req_valid  = {c3_req_valid,  cmp_req_valid[2:0]};
  assign spad_region     = {c3_region,     cmp_region[2:0]};
  assign spad_addr       = {c3_addr,       cmp_addr[2:0]};
  assign spad_write      = {c3_write,      cmp_write[2:0]};
  assign spad_wdata      = {c3_wdata,      cmp_wdata[2:0]};
  assign spad_wstrb      = {c3_wstrb,      cmp_wstrb[2:0]};
  assign spad_nbytes     = {c3_nbytes,     cmp_nbytes[2:0]};
  assign spad_resp_ready = {c3_resp_ready, cmp_resp_ready[2:0]};

  // Bit 3 stays 0 so compute cannot see or affect client 3 ready.
  assign cmp_req_ready = {1'b0, spad_req_ready[2:0]};
  assign cmp_resp_valid = spad_resp_valid;
  assign cmp_rdata      = spad_rdata;
  assign cmp_error      = spad_error;

  assign c3_req_ready  = spad_req_ready[3];
  assign c3_resp_valid = spad_resp_valid[3];
  assign c3_rdata      = spad_rdata[3];
  assign c3_error      = spad_error[3];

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
