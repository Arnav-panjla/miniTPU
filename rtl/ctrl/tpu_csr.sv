`default_nettype none

// AXI4-Lite control block for the MiniTPU CSR map in ISA_RUNTIME.
// Implementation of ADR-0008. Not a verification result.
//
// One outstanding write and one outstanding read. AW and W are accepted
// in either order and are not coupled to each other's valid. B and R
// stay asserted until the corresponding ready. WSTRB updates bytes of
// RW registers and of the instruction aperture. Write-only registers
// have no stored word: a byte whose strobe is low contributes 0.
// Reserved bits of a write must be zero or the write is SLVERR and
// changes nothing. ISA_RUNTIME does not allow those bits to be ignored.
//
// Counters do not measure anything. Per-cycle ctr_delta values are accumulated while the
// sequencer says busy, and saturates at 2^64-1. An accepted START clears
// all nine. This module does not instantiate the sequencer.
module tpu_csr #(
  parameter int R        = 8,
  parameter int C        = 8,
  parameter int CAP_K    = 256,
  parameter int CAP_A    = 32768,
  parameter int CAP_W    = 32768,
  parameter int CAP_ACC  = 16384,
  parameter int CAP_O    = 16384,
  parameter int CAP_IMEM = 256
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

  output logic         start,
  output logic [8:0]   program_length,
  output logic [30:0]  req_mult,
  output logic [5:0]   req_shift,

  input  logic         busy,
  input  logic         done,
  input  logic         error,
  input  logic [7:0]   fault_code,
  input  logic [8:0]   fault_pc,

  input  logic [7:0]   imem_addr,
  output logic [127:0] imem_rdata,

  input  logic [8:0][63:0] ctr_delta,
  output logic         irq
);
  import tpu_pkg::ID;
  import tpu_pkg::ABI_VERSION;

  localparam logic [1:0] RESP_OKAY   = 2'b00;
  localparam logic [1:0] RESP_SLVERR = 2'b10;

  localparam logic [3:0] K_NONE  = 4'd0;
  localparam logic [3:0] K_RO    = 4'd1;
  localparam logic [3:0] K_CTRL  = 4'd2;
  localparam logic [3:0] K_PROG  = 4'd3;
  localparam logic [3:0] K_IRQEN = 4'd4;
  localparam logic [3:0] K_ACK   = 4'd5;
  localparam logic [3:0] K_MULT  = 4'd6;
  localparam logic [3:0] K_SHIFT = 4'd7;
  localparam logic [3:0] K_IMEM  = 4'd8;

  localparam logic [31:0] A_ID       = 32'h0000_0000;
  localparam logic [31:0] A_ABI      = 32'h0000_0004;
  localparam logic [31:0] A_CAPARR   = 32'h0000_0008;
  localparam logic [31:0] A_CAPK     = 32'h0000_000C;
  localparam logic [31:0] A_CTRL     = 32'h0000_0010;
  localparam logic [31:0] A_STATUS   = 32'h0000_0014;
  localparam logic [31:0] A_PROG     = 32'h0000_0018;
  localparam logic [31:0] A_FAULT    = 32'h0000_001C;
  localparam logic [31:0] A_FPC      = 32'h0000_0020;
  localparam logic [31:0] A_IRQEN    = 32'h0000_0024;
  localparam logic [31:0] A_ACK      = 32'h0000_0028;
  localparam logic [31:0] A_MULT     = 32'h0000_002C;
  localparam logic [31:0] A_SHIFT    = 32'h0000_0030;
  localparam logic [31:0] A_CAPA     = 32'h0000_0034;
  localparam logic [31:0] A_CAPW     = 32'h0000_0038;
  localparam logic [31:0] A_CAPACC   = 32'h0000_003C;
  localparam logic [31:0] A_CAPO     = 32'h0000_0040;
  localparam logic [31:0] A_CAPIMEM  = 32'h0000_0044;

  localparam int IMEM_WORDS = 1024;
  localparam int CTR_N      = 9;

  logic        aw_hold_v;
  logic [31:0] aw_hold_addr;
  logic        w_hold_v;
  logic [31:0] w_hold_data;
  logic [3:0]  w_hold_strb;
  logic        b_valid_q;
  logic [1:0]  b_resp_q;

  logic        r_valid_q;
  logic [31:0] r_data_q;
  logic [1:0]  r_resp_q;

  logic [8:0]  prog_len_q;
  logic        irq_en_q;
  logic [30:0] mult_q;
  logic [5:0]  shift_q;
  logic        irq_q;
  logic        start_q;
  logic        done_d;
  logic        error_d;
  logic        done_hold_clr;
  logic        error_hold_clr;
  logic [63:0] ctr_q [CTR_N];
  logic [31:0] imem [IMEM_WORDS];

  logic        aw_fire;
  logic        w_fire;
  logic        have_aw;
  logic        have_w;
  logic        wr_commit;
  logic [31:0] commit_addr;
  logic [31:0] commit_data;
  logic [3:0]  commit_strb;
  logic        commit_aligned;
  logic [3:0]  commit_kind;
  logic [31:0] wo_eff;
  logic [31:0] prog_merged;
  logic [31:0] irqen_merged;
  logic [31:0] mult_merged;
  logic [31:0] shift_merged;
  logic        length_legal;
  logic        prog_value_ok;
  logic        shift_value_ok;
  logic        kind_cfg;
  logic        field_bad;
  logic        busy_block;
  logic        wr_ok;
  logic        do_start;
  logic        do_clear;
  logic        do_ack;
  logic        done_rise;
  logic        error_rise;
  logic        status_done;
  logic        status_error;

  logic [31:0] rd_data;
  logic        rd_slverr;

  generate
    if ((R < 1) || (R > 65535) || (C < 1) || (C > 65535) ||
        (CAP_K < 1) || (CAP_A < 1) || (CAP_W < 1) ||
        (CAP_ACC < 1) || (CAP_O < 1) || (CAP_IMEM < 1)) begin : g_bad_param
      initial $error("tpu_csr R, C, and capacities do not fit the CSR fields");
    end
  endgenerate

  function automatic logic [31:0] apply_strb(
    input logic [31:0] prior,
    input logic [31:0] data,
    input logic [3:0]  strb
  );
    logic [31:0] merged;
    merged = prior;
    for (int b = 0; b < 4; b++) begin
      if (strb[b])
        merged[8*b +: 8] = data[8*b +: 8];
    end
    return merged;
  endfunction

  function automatic logic [3:0] decode_addr(input logic [31:0] addr);
    if ((addr[31:8] == 24'h0000_01) && (addr[7:0] <= 8'h44))
      decode_addr = K_RO;
    else if (addr[31:12] == 20'h0000_1)
      decode_addr = K_IMEM;
    else begin
      case (addr)
        A_ID, A_ABI, A_CAPARR, A_CAPK, A_STATUS, A_FAULT, A_FPC,
        A_CAPA, A_CAPW, A_CAPACC, A_CAPO, A_CAPIMEM:
          decode_addr = K_RO;
        A_CTRL:  decode_addr = K_CTRL;
        A_PROG:  decode_addr = K_PROG;
        A_IRQEN: decode_addr = K_IRQEN;
        A_ACK:   decode_addr = K_ACK;
        A_MULT:  decode_addr = K_MULT;
        A_SHIFT: decode_addr = K_SHIFT;
        default: decode_addr = K_NONE;
      endcase
    end
  endfunction

  assign aw_fire = s_axi_awvalid && s_axi_awready;
  assign w_fire  = s_axi_wvalid && s_axi_wready;
  assign have_aw = aw_hold_v || aw_fire;
  assign have_w  = w_hold_v || w_fire;
  assign wr_commit   = have_aw && have_w && !b_valid_q;
  assign commit_addr = aw_fire ? s_axi_awaddr : aw_hold_addr;
  assign commit_data = w_fire ? s_axi_wdata : w_hold_data;
  assign commit_strb = w_fire ? s_axi_wstrb : w_hold_strb;
  assign commit_aligned = (commit_addr[1:0] == 2'b00);
  assign commit_kind = decode_addr(commit_addr);

  assign wo_eff       = apply_strb(32'h0, commit_data, commit_strb);
  assign prog_merged  = apply_strb({23'h0, prog_len_q}, commit_data, commit_strb);
  assign irqen_merged = apply_strb({31'h0, irq_en_q}, commit_data, commit_strb);
  assign mult_merged  = apply_strb({1'b0, mult_q}, commit_data, commit_strb);
  assign shift_merged = apply_strb({26'h0, shift_q}, commit_data, commit_strb);

  assign length_legal   = (prog_len_q >= 9'd1) && (prog_len_q <= 9'd256);
  assign prog_value_ok  = (prog_merged >= 32'd1) && (prog_merged <= 32'd256);
  assign shift_value_ok = (shift_merged <= 32'd62);
  assign kind_cfg = (commit_kind == K_CTRL) || (commit_kind == K_PROG) ||
                    (commit_kind == K_IRQEN) || (commit_kind == K_MULT) ||
                    (commit_kind == K_SHIFT) || (commit_kind == K_IMEM);
  // Defined fields only. Other bits of the merged write must be zero.
  assign field_bad =
      ((commit_kind == K_CTRL) && (|wo_eff[31:2])) ||
      ((commit_kind == K_CTRL) && (wo_eff[1:0] == 2'b11)) ||
      ((commit_kind == K_CTRL) && (wo_eff[1:0] == 2'b01) && !length_legal) ||
      ((commit_kind == K_ACK) && (|wo_eff[31:1])) ||
      ((commit_kind == K_IRQEN) && (|irqen_merged[31:1])) ||
      ((commit_kind == K_MULT) && mult_merged[31]) ||
      ((commit_kind == K_PROG) && !prog_value_ok) ||
      ((commit_kind == K_SHIFT) && !shift_value_ok);
  assign busy_block = busy && kind_cfg;
  assign wr_ok = wr_commit && commit_aligned && (commit_kind != K_NONE) &&
                 (commit_kind != K_RO) && !busy_block && !field_bad;

  assign do_start = wr_ok && (commit_kind == K_CTRL) &&
                    (wo_eff[1:0] == 2'b01);
  assign do_clear = wr_ok && (commit_kind == K_CTRL) &&
                    (wo_eff[1:0] == 2'b10);
  assign do_ack   = wr_ok && (commit_kind == K_ACK) && wo_eff[0];

  assign done_rise  = done && !done_d;
  assign error_rise = error && !error_d;
  assign status_error = error && !error_hold_clr;
  assign status_done  = done && !error && !done_hold_clr;

  assign s_axi_awready = rst_n && !aw_hold_v && !b_valid_q;
  assign s_axi_wready  = rst_n && !w_hold_v && !b_valid_q;
  assign s_axi_bvalid  = rst_n && b_valid_q;
  assign s_axi_bresp   = b_resp_q;
  assign s_axi_arready = rst_n && !r_valid_q;
  assign s_axi_rvalid  = rst_n && r_valid_q;
  assign s_axi_rresp   = r_resp_q;
  assign s_axi_rdata   = r_data_q;

  assign start          = rst_n && start_q;
  assign program_length = prog_len_q;
  assign req_mult       = mult_q;
  assign req_shift      = shift_q;
  assign irq            = rst_n && irq_en_q && irq_q;

  assign imem_rdata = {
      imem[{imem_addr, 2'b11}],
      imem[{imem_addr, 2'b10}],
      imem[{imem_addr, 2'b01}],
      imem[{imem_addr, 2'b00}]
  };

  // AXI4-Lite AWPROT/ARPROT are not part of this map.
  // verilator lint_off UNUSEDSIGNAL
  wire prot_unused = |{s_axi_awprot, s_axi_arprot};
  // verilator lint_on UNUSEDSIGNAL

  always_comb begin
    logic [3:0] idx;
    rd_data   = 32'h0;
    rd_slverr = 1'b1;
    if (s_axi_araddr[1:0] == 2'b00) begin
      case (decode_addr(s_axi_araddr))
        K_RO: begin
          rd_slverr = 1'b0;
          if ((s_axi_araddr[31:8] == 24'h0000_01) &&
              (s_axi_araddr[7:0] <= 8'h44)) begin
            idx = s_axi_araddr[6:3];
            if (idx <= 4'd8) begin
              if (s_axi_araddr[2])
                rd_data = ctr_q[idx][63:32];
              else
                rd_data = ctr_q[idx][31:0];
            end
          end else begin
            case (s_axi_araddr)
              A_ID:      rd_data = 32'(ID);
              A_ABI:     rd_data = 32'(ABI_VERSION);
              A_CAPARR:  rd_data = {16'(C), 16'(R)};
              A_CAPK:    rd_data = 32'(CAP_K);
              A_STATUS:  rd_data = {28'h0, irq_q, status_error, status_done, busy};
              A_FAULT:   rd_data = status_error ? {24'h0, fault_code} : 32'h0;
              A_FPC:     rd_data = status_error ? {23'h0, fault_pc} : 32'h0;
              A_CAPA:    rd_data = 32'(CAP_A);
              A_CAPW:    rd_data = 32'(CAP_W);
              A_CAPACC:  rd_data = 32'(CAP_ACC);
              A_CAPO:    rd_data = 32'(CAP_O);
              A_CAPIMEM: rd_data = 32'(CAP_IMEM);
              default:   rd_data = 32'h0;
            endcase
          end
        end
        K_CTRL, K_ACK: begin
          rd_data   = 32'h0;
          rd_slverr = 1'b0;
        end
        K_PROG: begin
          rd_data   = {23'h0, prog_len_q};
          rd_slverr = 1'b0;
        end
        K_IRQEN: begin
          rd_data   = {31'h0, irq_en_q};
          rd_slverr = 1'b0;
        end
        K_MULT: begin
          rd_data   = {1'b0, mult_q};
          rd_slverr = 1'b0;
        end
        K_SHIFT: begin
          rd_data   = {26'h0, shift_q};
          rd_slverr = 1'b0;
        end
        K_IMEM: begin
          rd_data   = imem[s_axi_araddr[11:2]];
          rd_slverr = 1'b0;
        end
        default: begin
          rd_data   = 32'h0;
          rd_slverr = 1'b1;
        end
      endcase
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      aw_hold_v    <= 1'b0;
      aw_hold_addr <= 32'h0;
      w_hold_v     <= 1'b0;
      w_hold_data  <= 32'h0;
      w_hold_strb  <= 4'h0;
      b_valid_q    <= 1'b0;
      b_resp_q     <= RESP_OKAY;
    end else if (wr_commit) begin
      b_valid_q    <= 1'b1;
      b_resp_q     <= wr_ok ? RESP_OKAY : RESP_SLVERR;
      aw_hold_v    <= 1'b0;
      w_hold_v     <= 1'b0;
    end else begin
      if (b_valid_q && s_axi_bready)
        b_valid_q <= 1'b0;
      if (aw_fire) begin
        aw_hold_v    <= 1'b1;
        aw_hold_addr <= s_axi_awaddr;
      end
      if (w_fire) begin
        w_hold_v    <= 1'b1;
        w_hold_data <= s_axi_wdata;
        w_hold_strb <= s_axi_wstrb;
      end
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      r_valid_q <= 1'b0;
      r_data_q  <= 32'h0;
      r_resp_q  <= RESP_OKAY;
    end else if (s_axi_arvalid && s_axi_arready) begin
      r_valid_q <= 1'b1;
      r_data_q  <= rd_data;
      r_resp_q  <= rd_slverr ? RESP_SLVERR : RESP_OKAY;
    end else if (r_valid_q && s_axi_rready) begin
      r_valid_q <= 1'b0;
    end
  end

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      prog_len_q     <= 9'h0;
      irq_en_q       <= 1'b0;
      mult_q         <= 31'h0;
      shift_q        <= 6'h0;
      irq_q          <= 1'b0;
      start_q        <= 1'b0;
      done_d         <= 1'b0;
      error_d        <= 1'b0;
      done_hold_clr  <= 1'b0;
      error_hold_clr <= 1'b0;
      for (int i = 0; i < CTR_N; i++)
        ctr_q[i] <= 64'h0;
      for (int w = 0; w < IMEM_WORDS; w++)
        imem[w] <= 32'h0;
    end else begin
      start_q <= do_start;
      done_d  <= done;
      error_d <= error;

      if (do_start || do_clear)
        irq_q <= 1'b0;
      else if (done_rise || error_rise)
        irq_q <= 1'b1;
      else if (do_ack)
        irq_q <= 1'b0;

      if (!done)
        done_hold_clr <= 1'b0;
      else if (do_start || do_clear)
        done_hold_clr <= 1'b1;

      if (!error)
        error_hold_clr <= 1'b0;
      else if (do_start || do_clear)
        error_hold_clr <= 1'b1;

      if (wr_ok && (commit_kind == K_PROG))
        prog_len_q <= prog_merged[8:0];
      if (wr_ok && (commit_kind == K_IRQEN))
        irq_en_q <= irqen_merged[0];
      if (wr_ok && (commit_kind == K_MULT))
        mult_q <= mult_merged[30:0];
      if (wr_ok && (commit_kind == K_SHIFT))
        shift_q <= shift_merged[5:0];

      if (wr_ok && (commit_kind == K_IMEM)) begin
        for (int b = 0; b < 4; b++) begin
          if (commit_strb[b])
            imem[commit_addr[11:2]][8*b +: 8] <= commit_data[8*b +: 8];
        end
      end

      // ctr_delta[0] busy cycles, [1] retired instructions, [2] MAC count,
      // [3] useful MAC count, [4] DMA read bytes, [5] DMA write bytes,
      // [6] compute steps, [7] DMA wait cycles, [8] compute stall cycles.
      // Event producers supply unsigned deltas. Overflow saturates.
      for (int i = 0; i < CTR_N; i++) begin
        if (do_start)
          ctr_q[i] <= 64'h0;
        else if (busy)
          ctr_q[i] <= (ctr_delta[i] > (64'hFFFF_FFFF_FFFF_FFFF - ctr_q[i]))
                      ? 64'hFFFF_FFFF_FFFF_FFFF : ctr_q[i] + ctr_delta[i];
      end
    end
  end
endmodule

`default_nettype wire
