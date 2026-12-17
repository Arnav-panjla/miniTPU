`default_nettype none

// Vector engine bound to scratchpad client 0. Clients 1..3 stay outside
// so a test can read and write the regions. Capacity parameters are the
// same values on both instances. This wrapper is not a verification result.
module tpu_vec_top #(
  parameter integer CAP_A   = 32768,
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

  // Index 0 is scratchpad client 1. Index 2 is client 3.
  input  logic [2:0]        mem_req_valid,
  output logic [2:0]        mem_req_ready,
  input  logic [2:0][1:0]   mem_region,
  input  logic [2:0][31:0]  mem_addr,
  input  logic [2:0]        mem_write,
  input  logic [2:0][63:0]  mem_wdata,
  input  logic [2:0][7:0]   mem_wstrb,
  input  logic [2:0][3:0]   mem_nbytes,
  output logic [2:0]        mem_resp_valid,
  input  logic [2:0]        mem_resp_ready,
  output logic [2:0][63:0]  mem_rdata,
  output logic [2:0]        mem_error,

  output logic [31:0]       conflict_cycles,
  output logic [31:0]       wait_cycles,
  output logic [31:0]       bank_conflict_cycles
);
  logic              vec_req_valid;
  logic              vec_req_ready;
  logic [1:0]        vec_region;
  logic [31:0]       vec_addr;
  logic              vec_write;
  logic [63:0]       vec_wdata;
  logic [7:0]        vec_wstrb;
  logic [3:0]        vec_nbytes;
  logic              vec_resp_valid;
  logic              vec_resp_ready;
  logic [63:0]       vec_rdata;
  logic              vec_error;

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

  assign spad_req_valid[0] = vec_req_valid;
  assign vec_req_ready     = spad_req_ready[0];
  assign spad_region[0]    = vec_region;
  assign spad_addr[0]      = vec_addr;
  assign spad_write[0]     = vec_write;
  assign spad_wdata[0]     = vec_wdata;
  assign spad_wstrb[0]     = vec_wstrb;
  assign spad_nbytes[0]    = vec_nbytes;
  assign vec_resp_valid    = spad_resp_valid[0];
  assign spad_resp_ready[0]= vec_resp_ready;
  assign vec_rdata         = spad_rdata[0];
  assign vec_error         = spad_error[0];

  genvar gi;
  generate
    for (gi = 0; gi < 3; gi = gi + 1) begin : g_mem
      assign spad_req_valid[gi+1]  = mem_req_valid[gi];
      assign mem_req_ready[gi]     = spad_req_ready[gi+1];
      assign spad_region[gi+1]     = mem_region[gi];
      assign spad_addr[gi+1]       = mem_addr[gi];
      assign spad_write[gi+1]      = mem_write[gi];
      assign spad_wdata[gi+1]      = mem_wdata[gi];
      assign spad_wstrb[gi+1]      = mem_wstrb[gi];
      assign spad_nbytes[gi+1]     = mem_nbytes[gi];
      assign mem_resp_valid[gi]    = spad_resp_valid[gi+1];
      assign spad_resp_ready[gi+1] = mem_resp_ready[gi];
      assign mem_rdata[gi]         = spad_rdata[gi+1];
      assign mem_error[gi]         = spad_error[gi+1];
    end
  endgenerate

  tpu_vec #(
    .CAP_W   (CAP_W),
    .CAP_ACC (CAP_ACC),
    .CAP_O   (CAP_O)
  ) u_vec (
    .clk            (clk),
    .rst_n          (rst_n),
    .cmd_valid      (cmd_valid),
    .cmd_ready      (cmd_ready),
    .op             (op),
    .m              (m),
    .n              (n),
    .k              (k),
    .acc_base       (acc_base),
    .other_base     (other_base),
    .multiplier     (multiplier),
    .shift          (shift),
    .resp_ready     (resp_ready),
    .resp_valid     (resp_valid),
    .status         (status),
    .sp_req_valid   (vec_req_valid),
    .sp_req_ready   (vec_req_ready),
    .sp_region      (vec_region),
    .sp_addr        (vec_addr),
    .sp_write       (vec_write),
    .sp_wdata       (vec_wdata),
    .sp_wstrb       (vec_wstrb),
    .sp_nbytes      (vec_nbytes),
    .sp_resp_valid  (vec_resp_valid),
    .sp_resp_ready  (vec_resp_ready),
    .sp_rdata       (vec_rdata),
    .sp_error       (vec_error)
  );

  tpu_spad #(
    .CAP_A   (CAP_A),
    .CAP_W   (CAP_W),
    .CAP_ACC (CAP_ACC),
    .CAP_O   (CAP_O)
  ) u_spad (
    .clk                  (clk),
    .rst_n                (rst_n),
    .req_valid            (spad_req_valid),
    .req_ready            (spad_req_ready),
    .region               (spad_region),
    .addr                 (spad_addr),
    .write                (spad_write),
    .wdata                (spad_wdata),
    .wstrb                (spad_wstrb),
    .nbytes               (spad_nbytes),
    .resp_valid           (spad_resp_valid),
    .resp_ready           (spad_resp_ready),
    .rdata                (spad_rdata),
    .error                (spad_error),
    .conflict_cycles      (conflict_cycles),
    .wait_cycles          (wait_cycles),
    .bank_conflict_cycles (bank_conflict_cycles)
  );
endmodule

`default_nettype wire
