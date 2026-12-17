`timescale 1ns/1ps
`default_nettype none

// MiniTPU DMA adapter. Instantiates P04 dma_top (READ_IMPL 0, WRITE_IMPL 0)
// and does not copy it. ADR-0009 is the contract. This file is not verified.
//
// dma_store 0 loads through MM2S into scratchpad writes. dma_store 1 stores
// through S2MM from scratchpad reads. The AXI4 master is the external-memory
// port. There is no memory model in this module. rst_n is dma_top.aresetn
// and is not pulsed to clear a sticky DMA error.
module tpu_dma_adapter #(
  parameter int CAP_A   = 32768,
  parameter int CAP_W   = 32768,
  parameter int CAP_ACC = 16384,
  parameter int CAP_O   = 16384
) (
  input  logic              clk,
  input  logic              rst_n,

  input  logic              dma_cmd_valid,
  output logic              dma_cmd_ready,
  input  logic              dma_store,
  input  logic [1:0]        dma_region,
  input  logic [31:0]       dma_ext_addr,
  input  logic [31:0]       dma_local,
  input  logic [31:0]       dma_nbytes,
  output logic              dma_resp_valid,
  input  logic              dma_resp_ready,
  output logic [7:0]        dma_status,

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
  input  logic [63:0]       sp_rdata,
  input  logic              sp_error,

  output logic              m_axi_arid,
  output logic [31:0]       m_axi_araddr,
  output logic [7:0]        m_axi_arlen,
  output logic [2:0]        m_axi_arsize,
  output logic [1:0]        m_axi_arburst,
  output logic              m_axi_arvalid,
  input  logic              m_axi_arready,
  input  logic              m_axi_rid,
  input  logic [63:0]       m_axi_rdata,
  input  logic [1:0]        m_axi_rresp,
  input  logic              m_axi_rlast,
  input  logic              m_axi_rvalid,
  output logic              m_axi_rready,
  output logic              m_axi_awid,
  output logic [31:0]       m_axi_awaddr,
  output logic [7:0]        m_axi_awlen,
  output logic [2:0]        m_axi_awsize,
  output logic [1:0]        m_axi_awburst,
  output logic              m_axi_awvalid,
  input  logic              m_axi_awready,
  output logic [63:0]       m_axi_wdata,
  output logic [7:0]        m_axi_wstrb,
  output logic              m_axi_wlast,
  output logic              m_axi_wvalid,
  input  logic              m_axi_wready,
  input  logic              m_axi_bid,
  input  logic [1:0]        m_axi_bresp,
  input  logic              m_axi_bvalid,
  output logic              m_axi_bready
);
  import tpu_pkg::ST_OK;
  import tpu_pkg::ST_RANGE;
  import tpu_pkg::ST_ALIGN;
  import tpu_pkg::ST_DMA_READ;
  import tpu_pkg::ST_DMA_WRITE;

  localparam logic [31:0] A_MM2S_CTRL = 32'h0000_0004;
  localparam logic [31:0] A_MM2S_SRC  = 32'h0000_0008;
  localparam logic [31:0] A_MM2S_LEN  = 32'h0000_000C;
  localparam logic [31:0] A_MM2S_STAT = 32'h0000_0010;
  localparam logic [31:0] A_S2MM_CTRL = 32'h0000_0014;
  localparam logic [31:0] A_S2MM_DST  = 32'h0000_0018;
  localparam logic [31:0] A_S2MM_LEN  = 32'h0000_001C;
  localparam logic [31:0] A_S2MM_STAT = 32'h0000_0020;

  localparam logic [3:0] S_IDLE    = 4'd0;
  localparam logic [3:0] S_RESP    = 4'd1;
  localparam logic [3:0] S_WSETUP  = 4'd2;
  localparam logic [3:0] S_WB      = 4'd3;
  localparam logic [3:0] S_RSETUP  = 4'd4;
  localparam logic [3:0] S_RR      = 4'd5;
  localparam logic [3:0] S_LD_BEAT = 4'd6;
  localparam logic [3:0] S_SP_REQ  = 4'd7;
  localparam logic [3:0] S_SP_RSP  = 4'd8;
  localparam logic [3:0] S_ST_PUSH = 4'd9;

  localparam logic [1:0] PH_SRC  = 2'd0;
  localparam logic [1:0] PH_LEN  = 2'd1;
  localparam logic [1:0] PH_CTRL = 2'd2;

  localparam logic [1:0] RET_LOAD  = 2'd0;
  localparam logic [1:0] RET_STORE = 2'd1;
  localparam logic [1:0] RET_PUSH  = 2'd2;

  generate
    if ((CAP_A < 1) || (CAP_W < 1) || (CAP_ACC < 1) || (CAP_O < 1)) begin : g_bad_cap
      initial $error("tpu_dma_adapter: capacity parameters must be positive");
    end
  endgenerate

  function automatic logic [31:0] region_cap(input logic [1:0] region);
    case (region)
      2'd0:    region_cap = 32'(CAP_A);
      2'd1:    region_cap = 32'(CAP_W);
      2'd2:    region_cap = 32'(CAP_ACC);
      default: region_cap = 32'(CAP_O);
    endcase
  endfunction

  function automatic logic local_out(
    input logic [1:0]  region,
    input logic [31:0] base,
    input logic [31:0] len
  );
    logic [32:0] end_w;
    logic [32:0] cap_w;
    begin
      end_w = {1'b0, base} + {1'b0, len};
      cap_w = {1'b0, region_cap(region)};
      local_out = ({1'b0, base} >= cap_w) || (end_w > cap_w);
    end
  endfunction

  // Low lanes of a beat. n == 0 selects nothing. n >= 8 selects the beat.
  function automatic logic [7:0] low_mask(input logic [31:0] n);
    if (n == 32'h0)
      low_mask = 8'h00;
    else if (n >= 32'd8)
      low_mask = 8'hFF;
    else begin
      case (n[2:0])
        3'd1:    low_mask = 8'h01;
        3'd2:    low_mask = 8'h03;
        3'd3:    low_mask = 8'h07;
        3'd4:    low_mask = 8'h0F;
        3'd5:    low_mask = 8'h1F;
        3'd6:    low_mask = 8'h3F;
        default: low_mask = 8'h7F;
      endcase
    end
  endfunction

  function automatic logic [7:0] classify(
    input logic [1:0]  region,
    input logic [2:0]  ext_align,
    input logic [31:0] local_addr,
    input logic [31:0] nbytes
  );
    if (nbytes == 32'h0)
      classify = 8'(ST_RANGE);
    else if ((ext_align != 3'h0) || (nbytes[2:0] != 3'h0) ||
             (local_addr[2:0] != 3'h0))
      classify = 8'(ST_ALIGN);
    else if (local_out(region, local_addr, nbytes))
      classify = 8'(ST_RANGE);
    else
      classify = 8'(ST_OK);
  endfunction

  function automatic logic [7:0] dma_fault(input logic store);
    if (store)
      dma_fault = 8'(ST_DMA_WRITE);
    else
      dma_fault = 8'(ST_DMA_READ);
  endfunction

  function automatic logic [31:0] src_reg(input logic store);
    src_reg = store ? A_S2MM_DST : A_MM2S_SRC;
  endfunction

  function automatic logic [31:0] len_reg(input logic store);
    len_reg = store ? A_S2MM_LEN : A_MM2S_LEN;
  endfunction

  function automatic logic [31:0] ctrl_reg(input logic store);
    ctrl_reg = store ? A_S2MM_CTRL : A_MM2S_CTRL;
  endfunction

  function automatic logic [31:0] stat_reg(input logic store);
    stat_reg = store ? A_S2MM_STAT : A_MM2S_STAT;
  endfunction

  function automatic logic [3:0] beat_nbytes(input logic [31:0] n);
    if (n >= 32'd8)
      beat_nbytes = 4'd8;
    else
      beat_nbytes = n[3:0];
  endfunction

  logic [3:0]  state_q;
  logic        stuck_q;
  logic        store_q;
  logic [1:0]  region_q;
  logic [31:0] local_q;
  logic [31:0] bytes_left_q;
  logic [7:0]  status_q;
  logic        early_q;
  logic        load_abort_q;
  logic        local_done_q;
  logic        poll_final_q;
  logic        poll_push_q;
  logic        push_q;
  logic [1:0]  ret_q;
  logic [1:0]  prog_q;
  logic        aw_done_q;
  logic        w_done_q;
  logic [31:0] lite_addr_q;
  logic [31:0] lite_data_q;

  logic [1:0]  sp_region_q;
  logic [31:0] sp_addr_q;
  logic        sp_write_q;
  logic [63:0] sp_wdata_q;
  logic [7:0]  sp_wstrb_q;
  logic [3:0]  sp_nbytes_q;
  logic [63:0] beat_q;
  logic [7:0]  beat_keep_q;
  logic        beat_last_q;
  logic [31:0] beat_span_q;

  logic        lite_awready;
  logic        lite_wready;
  logic [1:0]  lite_bresp;
  logic        lite_bvalid;
  logic        lite_arready;
  logic [31:0] lite_rdata;
  logic [1:0]  lite_rresp;
  logic        lite_rvalid;

  logic [63:0] mm_tdata;
  logic [7:0]  mm_tkeep;
  logic        mm_tlast;
  logic        mm_tvalid;
  logic        mm_tready;
  logic        ss_tready;

  // P04 IRQ stays masked. IRQ_ENABLE is left at reset.
  /* verilator lint_off UNUSEDSIGNAL */
  logic        dma_irq;
  /* verilator lint_on UNUSEDSIGNAL */

  logic        lite_awvalid;
  logic        lite_wvalid;
  logic        lite_bready;
  logic        lite_arvalid;
  logic        lite_rready;

  wire         aw_fire = lite_awvalid && lite_awready;
  wire         w_fire  = lite_wvalid && lite_wready;
  wire [31:0]  load_span = (bytes_left_q >= 32'd8) ? 32'd8 : bytes_left_q;
  wire [7:0]   load_strb = mm_tkeep & low_mask(load_span);
  wire         beat_taken = push_q && ss_tready && rst_n;
  wire         store_last_beat = push_q && (bytes_left_q <= beat_span_q);
  wire [31:0]  store_next_left = bytes_left_q - beat_span_q;
  wire [31:0]  store_next_span =
      (store_next_left >= 32'd8) ? 32'd8 : store_next_left;
  wire         local_done_now = local_done_q || (beat_taken && store_last_beat);
  // P04 packs idle in [0], busy in [1], done in [2], error in [3], and the
  // code in [7:4] only while error is set. Anything else is not that word.
  wire         stat_bad = (lite_rdata[0] != ~lite_rdata[1]) ||
                          (lite_rdata[31:8] != 24'h0) ||
                          (!lite_rdata[3] && (lite_rdata[7:4] != 4'h0));

  assign dma_cmd_ready  = rst_n && (state_q == S_IDLE) && !stuck_q;
  assign dma_resp_valid = (state_q == S_RESP);
  assign dma_status     = status_q;

  assign sp_req_valid  = rst_n && (state_q == S_SP_REQ);
  assign sp_resp_ready = rst_n && (state_q == S_SP_RSP) && sp_resp_valid;
  assign sp_region     = sp_region_q;
  assign sp_addr       = sp_addr_q;
  assign sp_write      = sp_write_q;
  assign sp_wdata      = sp_wdata_q;
  assign sp_wstrb      = sp_wstrb_q;
  assign sp_nbytes     = sp_nbytes_q;

  assign lite_awvalid = rst_n && (state_q == S_WSETUP) && !aw_done_q;
  assign lite_wvalid  = rst_n && (state_q == S_WSETUP) && !w_done_q;
  assign lite_bready  = rst_n && (state_q == S_WB);
  assign lite_arvalid = rst_n && (state_q == S_RSETUP);
  assign lite_rready  = rst_n && (state_q == S_RR);

  // Backpressure is legal on MM2S. TVALID on S2MM stays high for the whole
  // beat, including while a status read is in flight, until TREADY or a
  // P04 error withdraws an unaccepted beat.
  assign mm_tready = rst_n && (state_q == S_LD_BEAT);

  dma_top #(
    .READ_IMPL  (0),
    .WRITE_IMPL (0)
  ) u_dma (
    .aclk          (clk),
    .aresetn       (rst_n),
    .s_axi_awaddr  (lite_addr_q),
    .s_axi_awprot  (3'b000),
    .s_axi_awvalid (lite_awvalid),
    .s_axi_awready (lite_awready),
    .s_axi_wdata   (lite_data_q),
    .s_axi_wstrb   (4'hF),
    .s_axi_wvalid  (lite_wvalid),
    .s_axi_wready  (lite_wready),
    .s_axi_bresp   (lite_bresp),
    .s_axi_bvalid  (lite_bvalid),
    .s_axi_bready  (lite_bready),
    .s_axi_araddr  (lite_addr_q),
    .s_axi_arprot  (3'b000),
    .s_axi_arvalid (lite_arvalid),
    .s_axi_arready (lite_arready),
    .s_axi_rdata   (lite_rdata),
    .s_axi_rresp   (lite_rresp),
    .s_axi_rvalid  (lite_rvalid),
    .s_axi_rready  (lite_rready),
    .irq           (dma_irq),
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
    .m_axi_bready  (m_axi_bready),
    .m_axis_tdata  (mm_tdata),
    .m_axis_tkeep  (mm_tkeep),
    .m_axis_tlast  (mm_tlast),
    .m_axis_tvalid (mm_tvalid),
    .m_axis_tready (mm_tready),
    .s_axis_tdata  (beat_q),
    .s_axis_tkeep  (beat_keep_q),
    .s_axis_tlast  (beat_last_q),
    .s_axis_tvalid (push_q && rst_n),
    .s_axis_tready (ss_tready)
  );

  always_ff @(posedge clk) begin
    if (!rst_n) begin
      state_q      <= S_IDLE;
      stuck_q      <= 1'b0;
      store_q      <= 1'b0;
      region_q     <= 2'b00;
      local_q      <= 32'h0;
      bytes_left_q <= 32'h0;
      status_q     <= 8'(ST_OK);
      early_q      <= 1'b0;
      load_abort_q <= 1'b0;
      local_done_q <= 1'b0;
      poll_final_q <= 1'b0;
      poll_push_q  <= 1'b0;
      push_q       <= 1'b0;
      ret_q        <= RET_LOAD;
      prog_q       <= PH_SRC;
      aw_done_q    <= 1'b0;
      w_done_q     <= 1'b0;
      lite_addr_q  <= 32'h0;
      lite_data_q  <= 32'h0;
      sp_region_q  <= 2'b00;
      sp_addr_q    <= 32'h0;
      sp_write_q   <= 1'b0;
      sp_wdata_q   <= 64'h0;
      sp_wstrb_q   <= 8'h0;
      sp_nbytes_q  <= 4'h0;
      beat_q       <= 64'h0;
      beat_keep_q  <= 8'h0;
      beat_last_q  <= 1'b0;
      beat_span_q  <= 32'h0;
    end else begin
      // One S2MM beat. Pointers move on the handshake. The beat registers
      // that feed tdata/tkeep/tlast stay put until the next read returns.
      if (beat_taken) begin
        push_q       <= 1'b0;
        local_q      <= local_q + beat_span_q;
        bytes_left_q <= bytes_left_q - beat_span_q;
        if (store_last_beat) begin
          local_done_q <= 1'b1;
        end else begin
          sp_region_q <= region_q;
          sp_addr_q   <= local_q + beat_span_q;
          sp_write_q  <= 1'b0;
          sp_wdata_q  <= 64'h0;
          sp_wstrb_q  <= 8'h0;
          beat_span_q <= store_next_span;
          sp_nbytes_q <= beat_nbytes(store_next_span);
        end
      end

      case (state_q)
        S_IDLE: begin
          if (dma_cmd_valid && !stuck_q) begin
            store_q      <= dma_store;
            region_q     <= dma_region;
            local_q      <= dma_local;
            bytes_left_q <= dma_nbytes;
            early_q      <= 1'b0;
            load_abort_q <= 1'b0;
            local_done_q <= 1'b0;
            poll_final_q <= 1'b0;
            poll_push_q  <= 1'b0;
            push_q       <= 1'b0;
            status_q     <= classify(dma_region, dma_ext_addr[2:0], dma_local, dma_nbytes);
            if (classify(dma_region, dma_ext_addr[2:0], dma_local, dma_nbytes) != 8'(ST_OK)) begin
              state_q <= S_RESP;
            end else begin
              lite_addr_q <= src_reg(dma_store);
              lite_data_q <= dma_ext_addr;
              prog_q      <= PH_SRC;
              aw_done_q   <= 1'b0;
              w_done_q    <= 1'b0;
              state_q     <= S_WSETUP;
            end
          end
        end

        S_RESP: begin
          push_q <= 1'b0;
          if (dma_resp_ready)
            state_q <= S_IDLE;
        end

        S_WSETUP: begin
          if (aw_fire)
            aw_done_q <= 1'b1;
          if (w_fire)
            w_done_q <= 1'b1;
          if ((aw_done_q || aw_fire) && (w_done_q || w_fire))
            state_q <= S_WB;
        end

        S_WB: begin
          if (lite_bvalid) begin
            if (lite_bresp != 2'b00) begin
              status_q <= dma_fault(store_q);
              if (prog_q == PH_CTRL)
                stuck_q <= 1'b1;
              state_q <= S_RESP;
            end else begin
              case (prog_q)
                PH_SRC: begin
                  lite_addr_q <= len_reg(store_q);
                  lite_data_q <= bytes_left_q;
                  prog_q      <= PH_LEN;
                  aw_done_q   <= 1'b0;
                  w_done_q    <= 1'b0;
                  state_q     <= S_WSETUP;
                end
                PH_LEN: begin
                  lite_addr_q <= ctrl_reg(store_q);
                  lite_data_q <= 32'h1;
                  prog_q      <= PH_CTRL;
                  aw_done_q   <= 1'b0;
                  w_done_q    <= 1'b0;
                  state_q     <= S_WSETUP;
                end
                default: begin
                  poll_final_q <= 1'b0;
                  poll_push_q  <= 1'b0;
                  ret_q        <= store_q ? RET_STORE : RET_LOAD;
                  lite_addr_q  <= stat_reg(store_q);
                  state_q      <= S_RSETUP;
                end
              endcase
            end
          end
        end

        S_RSETUP: begin
          if (poll_push_q && beat_taken && !lite_arready) begin
            poll_push_q <= 1'b0;
            if (store_last_beat) begin
              poll_final_q <= 1'b1;
              lite_addr_q  <= stat_reg(store_q);
              state_q      <= S_RSETUP;
            end else begin
              state_q <= S_SP_REQ;
            end
          end else if (lite_arready) begin
            state_q <= S_RR;
          end
        end

        S_RR: begin
          if (lite_rvalid) begin
            if ((lite_rresp != 2'b00) || lite_rdata[3] || stat_bad) begin
              // Bit 3 is the P04 error. A busy error is the engine halt.
              status_q <= dma_fault(store_q);
              push_q   <= 1'b0;
              if ((lite_rresp != 2'b00) || lite_rdata[1] || stat_bad)
                stuck_q <= 1'b1;
              if ((lite_rresp == 2'b00) && !store_q) begin
                load_abort_q <= 1'b1;
                state_q      <= S_LD_BEAT;
              end else begin
                state_q <= S_RESP;
              end
            end else if (lite_rdata[2] && !early_q &&
                         ((beat_taken && store_last_beat) ||
                          (!beat_taken && !push_q && local_done_q &&
                           (bytes_left_q == 32'h0)))) begin
              status_q <= 8'(ST_OK);
              push_q   <= 1'b0;
              state_q  <= S_RESP;
            end else if (lite_rdata[2]) begin
              status_q <= dma_fault(store_q);
              push_q   <= 1'b0;
              if (lite_rdata[1])
                stuck_q <= 1'b1;
              state_q <= S_RESP;
            end else if (poll_push_q && push_q && !beat_taken) begin
              state_q <= S_ST_PUSH;
            end else if (store_q && !local_done_now &&
                         (beat_taken || (poll_push_q && !push_q)) &&
                         !(beat_taken && store_last_beat)) begin
              poll_push_q <= 1'b0;
              state_q     <= S_SP_REQ;
            end else if (poll_final_q || local_done_now || early_q) begin
              poll_final_q <= 1'b1;
              poll_push_q  <= 1'b0;
              if (store_q) begin
                lite_addr_q <= stat_reg(store_q);
                state_q     <= S_RSETUP;
              end else begin
                state_q <= S_LD_BEAT;
              end
            end else begin
              case (ret_q)
                RET_STORE: begin
                  sp_region_q <= region_q;
                  sp_addr_q   <= local_q;
                  sp_write_q  <= 1'b0;
                  sp_wdata_q  <= 64'h0;
                  sp_wstrb_q  <= 8'h0;
                  beat_span_q <= (bytes_left_q >= 32'd8) ? 32'd8 : bytes_left_q;
                  sp_nbytes_q <= beat_nbytes(bytes_left_q);
                  state_q     <= S_SP_REQ;
                end
                RET_PUSH: state_q <= S_ST_PUSH;
                default:  state_q <= S_LD_BEAT;
              endcase
            end
          end
        end

        S_LD_BEAT: begin
          if ((bytes_left_q != 32'h0) && !early_q && mm_tvalid) begin
            if (mm_tlast && (bytes_left_q > load_span))
              early_q <= 1'b1;
            else if (bytes_left_q <= load_span)
              local_done_q <= 1'b1;
            bytes_left_q <= bytes_left_q - load_span;
            local_q      <= local_q + load_span;
            if (load_strb != 8'h00) begin
              sp_region_q <= region_q;
              sp_addr_q   <= local_q;
              sp_write_q  <= 1'b1;
              sp_wdata_q  <= mm_tdata;
              sp_wstrb_q  <= load_strb;
              sp_nbytes_q <= beat_nbytes(load_span);
              state_q     <= S_SP_REQ;
            end
          end else if (mm_tvalid) begin
            // tlast ended the packet, or the programmed bytes are already
            // counted. Accept the beat and do not write it.
          end else if (load_abort_q) begin
            state_q <= S_RESP;
          end else begin
            poll_final_q <= early_q || local_done_q || (bytes_left_q == 32'h0);
            poll_push_q  <= 1'b0;
            ret_q        <= RET_LOAD;
            lite_addr_q  <= A_MM2S_STAT;
            state_q      <= S_RSETUP;
          end
        end

        S_SP_REQ: begin
          if (sp_req_ready)
            state_q <= S_SP_RSP;
        end

        S_SP_RSP: begin
          if (sp_resp_valid) begin
            if (sp_error) begin
              status_q <= dma_fault(store_q);
              stuck_q  <= 1'b1;
              push_q   <= 1'b0;
              state_q  <= S_RESP;
            end else if (store_q) begin
              beat_q      <= sp_rdata;
              beat_keep_q <= low_mask(beat_span_q);
              beat_last_q <= (bytes_left_q <= beat_span_q);
              push_q      <= 1'b1;
              state_q     <= S_ST_PUSH;
            end else begin
              state_q <= S_LD_BEAT;
            end
          end
        end

        S_ST_PUSH: begin
          if (beat_taken) begin
            poll_push_q <= 1'b0;
            if (store_last_beat) begin
              poll_final_q <= 1'b1;
              lite_addr_q  <= stat_reg(store_q);
              state_q      <= S_RSETUP;
            end else begin
              state_q <= S_SP_REQ;
            end
          end else if (push_q) begin
            // Hold TVALID. The status read does not withdraw the beat.
            poll_final_q <= 1'b0;
            poll_push_q  <= 1'b1;
            ret_q        <= RET_PUSH;
            lite_addr_q  <= stat_reg(store_q);
            state_q      <= S_RSETUP;
          end else if (local_done_q) begin
            poll_final_q <= 1'b1;
            lite_addr_q  <= stat_reg(store_q);
            state_q      <= S_RSETUP;
          end else begin
            state_q <= S_SP_REQ;
          end
        end

        default: begin
          push_q  <= 1'b0;
          state_q <= S_IDLE;
        end
      endcase
    end
  end
endmodule

`default_nettype wire
