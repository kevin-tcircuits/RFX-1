// SPDX-License-Identifier: Apache-2.0
// RFX-1 Wishbone B4 Slave — Register map decode, single-cycle ack
`default_nettype none
`include "rfx_pkg.v"

module rfx_wb_slave (
    input  wire        clk,
    input  wire        rst_n,

    // Wishbone slave interface
    input  wire        wbs_cyc_i,
    input  wire        wbs_stb_i,
    input  wire        wbs_we_i,
    input  wire [3:0]  wbs_sel_i,
    input  wire [31:0] wbs_adr_i,
    input  wire [31:0] wbs_dat_i,
    output reg         wbs_ack_o,
    output reg  [31:0] wbs_dat_o,

    // Control / status registers
    output reg  [31:0] reg_ctrl,
    input  wire [31:0] reg_status,
    output reg  [31:0] reg_irq_en,
    input  wire [31:0] reg_irq_flags_in,
    output reg  [31:0] reg_irq_flags_clr,   // W1C pulse
    output reg  [31:0] reg_ctx_sel,
    output reg  [31:0] reg_rate_div0,
    output reg  [31:0] reg_rate_div1,
    output reg  [31:0] reg_rate_div2,
    output reg  [31:0] reg_rate_div3,

    // Peripheral config interface
    output reg         periph_wr_en,
    output reg  [5:0]  periph_addr,
    output reg  [31:0] periph_wr_data,
    input  wire [31:0] periph_rd_data,

    // Fabric I/O interface
    output reg         fio_wr_en,
    output reg  [5:0]  fio_addr,
    output reg  [31:0] fio_wr_data,
    input  wire [31:0] fio_rd_data,

    // Context SRAM interface
    output wire        ctx_sram_wr_en,
    output wire [9:0]  ctx_sram_addr,
    output wire [31:0] ctx_sram_wr_data,
    input  wire [31:0] ctx_sram_rd_data
);

    // Address decode
    wire        wb_valid = wbs_cyc_i & wbs_stb_i & ~wbs_ack_o;
    wire [11:0] addr     = wbs_adr_i[11:0];

    // Address ranges
    wire addr_ctrl       = (addr == `RFX_REG_CTRL);
    wire addr_status     = (addr == `RFX_REG_STATUS);
    wire addr_irq_en     = (addr == `RFX_REG_IRQ_EN);
    wire addr_irq_flags  = (addr == `RFX_REG_IRQ_FLAGS);
    wire addr_ctx_sel    = (addr == `RFX_REG_CTX_SEL);
    wire addr_rate_div0  = (addr == `RFX_REG_RATE_DIV0);
    wire addr_rate_div1  = (addr == `RFX_REG_RATE_DIV1);
    wire addr_rate_div2  = (addr == `RFX_REG_RATE_DIV2);
    wire addr_rate_div3  = (addr == `RFX_REG_RATE_DIV3);
    wire addr_periph     = (addr >= `RFX_REG_PERIPH_BASE) && (addr <= `RFX_REG_PERIPH_END);
    wire addr_fio        = (addr >= `RFX_REG_FIO_BASE) && (addr <= `RFX_REG_FIO_END);
    wire addr_ctx_sram   = (addr >= `RFX_REG_CTX_BASE) && (addr <= `RFX_REG_CTX_END);

    // SRAM address mapping — address is always driven for synchronous SRAM read
    assign ctx_sram_addr    = (addr - `RFX_REG_CTX_BASE) >> 2;
    assign ctx_sram_wr_en   = wb_valid & wbs_we_i & addr_ctx_sram;
    assign ctx_sram_wr_data = wbs_dat_i;

    // SRAM read pipeline: synchronous SRAM needs 1 extra cycle for reads
    reg sram_rd_pending;

    // Read mux — non-SRAM sources are combinational, SRAM is 1-cycle latent
    reg [31:0] rd_data;
    always @(*) begin
        rd_data = 32'd0;
        if (addr_ctrl)          rd_data = reg_ctrl;
        else if (addr_status)   rd_data = reg_status;
        else if (addr_irq_en)   rd_data = reg_irq_en;
        else if (addr_irq_flags) rd_data = reg_irq_flags_in;
        else if (addr_ctx_sel)  rd_data = reg_ctx_sel;
        else if (addr_rate_div0) rd_data = reg_rate_div0;
        else if (addr_rate_div1) rd_data = reg_rate_div1;
        else if (addr_rate_div2) rd_data = reg_rate_div2;
        else if (addr_rate_div3) rd_data = reg_rate_div3;
        else if (addr_periph)   rd_data = periph_rd_data;
        else if (addr_fio)      rd_data = fio_rd_data;
        else if (addr_ctx_sram) rd_data = ctx_sram_rd_data;
    end

    // Main bus logic
    always @(posedge clk) begin
        if (!rst_n) begin
            wbs_ack_o       <= 1'b0;
            wbs_dat_o       <= 32'd0;
            reg_ctrl        <= 32'd0;
            reg_irq_en      <= 32'd0;
            reg_irq_flags_clr <= 32'd0;
            reg_ctx_sel     <= 32'd0;
            reg_rate_div0   <= 32'd0;
            reg_rate_div1   <= 32'd0;
            reg_rate_div2   <= 32'd0;
            reg_rate_div3   <= 32'd0;
            periph_wr_en    <= 1'b0;
            periph_addr     <= 6'd0;
            periph_wr_data  <= 32'd0;
            fio_wr_en       <= 1'b0;
            fio_addr        <= 6'd0;
            fio_wr_data     <= 32'd0;
            sram_rd_pending <= 1'b0;
        end else begin
            // Default: clear pulse signals
            wbs_ack_o       <= 1'b0;
            reg_irq_flags_clr <= 32'd0;
            periph_wr_en    <= 1'b0;
            fio_wr_en       <= 1'b0;

            if (sram_rd_pending) begin
                // Cycle 2 of SRAM read: data now valid from synchronous SRAM
                sram_rd_pending <= 1'b0;
                wbs_ack_o <= 1'b1;
                wbs_dat_o <= ctx_sram_rd_data;
            end else if (wb_valid) begin
                if (addr_ctx_sram && !wbs_we_i) begin
                    // SRAM read: defer ack by 1 cycle (synchronous read latency)
                    sram_rd_pending <= 1'b1;
                end else begin
                    // All other accesses: immediate ack
                    wbs_ack_o <= 1'b1;
                    wbs_dat_o <= rd_data;
                end

                if (wbs_we_i) begin
                    // Write path
                    if (addr_ctrl)          reg_ctrl        <= wbs_dat_i;
                    else if (addr_irq_en)   reg_irq_en      <= wbs_dat_i;
                    else if (addr_irq_flags) reg_irq_flags_clr <= wbs_dat_i; // W1C pulse
                    else if (addr_ctx_sel)  reg_ctx_sel     <= wbs_dat_i;
                    else if (addr_rate_div0) reg_rate_div0  <= wbs_dat_i;
                    else if (addr_rate_div1) reg_rate_div1  <= wbs_dat_i;
                    else if (addr_rate_div2) reg_rate_div2  <= wbs_dat_i;
                    else if (addr_rate_div3) reg_rate_div3  <= wbs_dat_i;
                    else if (addr_periph) begin
                        periph_wr_en   <= 1'b1;
                        periph_addr    <= (addr - `RFX_REG_PERIPH_BASE) >> 2;
                        periph_wr_data <= wbs_dat_i;
                    end
                    else if (addr_fio) begin
                        fio_wr_en   <= 1'b1;
                        fio_addr    <= (addr - `RFX_REG_FIO_BASE) >> 2;
                        fio_wr_data <= wbs_dat_i;
                    end
                    // ctx_sram write: immediate ack (write is fire-and-forget)
                end else begin
                    // Read path: route peripheral/fio addresses for read
                    if (addr_periph) begin
                        periph_addr <= (addr - `RFX_REG_PERIPH_BASE) >> 2;
                    end
                    else if (addr_fio) begin
                        fio_addr <= (addr - `RFX_REG_FIO_BASE) >> 2;
                    end
                end
            end
        end
    end

endmodule
`default_nettype wire
