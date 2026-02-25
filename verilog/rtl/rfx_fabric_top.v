// SPDX-License-Identifier: Apache-2.0
// RFX-1 Fabric Top — Replaces user_proj_example
// Instantiates: WB slave, context SRAM, config controller, clock/IRQ control,
// tile grid, and peripheral bank.
`default_nettype none
`include "defines.v"
`include "rfx_pkg.v"

module rfx_fabric_top (
`ifdef USE_POWER_PINS
    inout vccd1,
    inout vssd1,
`endif

    // Wishbone Slave ports (WB MI A)
    input  wire        wb_clk_i,
    input  wire        wb_rst_i,
    input  wire        wbs_stb_i,
    input  wire        wbs_cyc_i,
    input  wire        wbs_we_i,
    input  wire [3:0]  wbs_sel_i,
    input  wire [31:0] wbs_dat_i,
    input  wire [31:0] wbs_adr_i,
    output wire        wbs_ack_o,
    output wire [31:0] wbs_dat_o,

    // Logic Analyzer Signals
    input  wire [127:0] la_data_in,
    output wire [127:0] la_data_out,
    input  wire [127:0] la_oenb,

    // IOs (all 38 pins)
    input  wire [`MPRJ_IO_PADS-1:0] io_in,
    output wire [`MPRJ_IO_PADS-1:0] io_out,
    output wire [`MPRJ_IO_PADS-1:0] io_oeb,

    // Independent clock
    input  wire        user_clock2,

    // IRQ
    output wire [2:0]  irq
);

    // ============================================================
    // Internal reset (active-low from active-high wb_rst_i)
    // ============================================================
    wire rst_n = ~wb_rst_i;

    // ============================================================
    // Wishbone Slave
    // ============================================================
    wire [31:0] reg_ctrl;
    wire [31:0] reg_status;
    wire [31:0] reg_irq_en;
    wire [31:0] reg_irq_flags_in;
    wire [31:0] reg_irq_flags_clr;
    wire [31:0] reg_ctx_sel;
    wire [31:0] reg_rate_div0, reg_rate_div1, reg_rate_div2, reg_rate_div3;

    wire        periph_wr_en;
    wire [5:0]  periph_addr;
    wire [31:0] periph_wr_data;
    wire [31:0] periph_rd_data;

    wire        fio_wr_en;
    wire [5:0]  fio_addr;
    wire [31:0] fio_wr_data;
    wire [31:0] fio_rd_data;

    wire        ctx_sram_wb_wr_en;
    wire [9:0]  ctx_sram_wb_addr;
    wire [31:0] ctx_sram_wb_wr_data;
    wire [31:0] ctx_sram_wb_rd_data;

    rfx_wb_slave u_wb_slave (
        .clk            (wb_clk_i),
        .rst_n          (rst_n),
        .wbs_cyc_i      (wbs_cyc_i),
        .wbs_stb_i      (wbs_stb_i),
        .wbs_we_i       (wbs_we_i),
        .wbs_sel_i      (wbs_sel_i),
        .wbs_adr_i      (wbs_adr_i),
        .wbs_dat_i      (wbs_dat_i),
        .wbs_ack_o      (wbs_ack_o),
        .wbs_dat_o      (wbs_dat_o),
        .reg_ctrl       (reg_ctrl),
        .reg_status     (reg_status),
        .reg_irq_en     (reg_irq_en),
        .reg_irq_flags_in (reg_irq_flags_in),
        .reg_irq_flags_clr(reg_irq_flags_clr),
        .reg_ctx_sel    (reg_ctx_sel),
        .reg_rate_div0  (reg_rate_div0),
        .reg_rate_div1  (reg_rate_div1),
        .reg_rate_div2  (reg_rate_div2),
        .reg_rate_div3  (reg_rate_div3),
        .periph_wr_en   (periph_wr_en),
        .periph_addr    (periph_addr),
        .periph_wr_data (periph_wr_data),
        .periph_rd_data (periph_rd_data),
        .fio_wr_en      (fio_wr_en),
        .fio_addr       (fio_addr),
        .fio_wr_data    (fio_wr_data),
        .fio_rd_data    (fio_rd_data),
        .ctx_sram_wr_en (ctx_sram_wb_wr_en),
        .ctx_sram_addr  (ctx_sram_wb_addr),
        .ctx_sram_wr_data(ctx_sram_wb_wr_data),
        .ctx_sram_rd_data(ctx_sram_wb_rd_data)
    );

    // ============================================================
    // Context SRAM (dual-port)
    // ============================================================
    wire [9:0]  cfg_sram_rd_addr;
    wire [31:0] cfg_sram_rd_data;
    wire        cfg_sram_wr_en;
    wire [9:0]  cfg_sram_wr_addr;
    wire [31:0] cfg_sram_wr_data;

    rfx_ctx_sram u_ctx_sram (
        .clk       (wb_clk_i),
        .rst_n     (rst_n),
        // Port A: Wishbone + config controller write
        .a_wr_en   (ctx_sram_wb_wr_en | cfg_sram_wr_en),
        .a_addr    (cfg_sram_wr_en ? cfg_sram_wr_addr : ctx_sram_wb_addr),
        .a_wr_data (cfg_sram_wr_en ? cfg_sram_wr_data : ctx_sram_wb_wr_data),
        .a_rd_data (ctx_sram_wb_rd_data),
        // Port B: Config controller read
        .b_addr    (cfg_sram_rd_addr),
        .b_rd_data (cfg_sram_rd_data)
    );

    // ============================================================
    // Config Controller
    // ============================================================
    wire        cfg_busy;
    wire        cfg_done;
    wire [75:0] cfg_data;
    wire [7:0]  cfg_tile_addr;
    wire        cfg_wr_en;
    wire        state_save;
    wire        state_restore;
    wire [7:0]  state_tile_addr;
    wire [31:0] state_save_data;
    wire [31:0] state_restore_data;

    rfx_config_ctrl u_config_ctrl (
        .clk              (wb_clk_i),
        .rst_n            (rst_n),
        .ctx_load         (reg_ctrl[`RFX_CTRL_CTX_LOAD]),
        .ctx_switch       (reg_ctrl[`RFX_CTRL_CTX_SWITCH]),
        .ctx_sel          (reg_ctx_sel[1:0]),
        .busy             (cfg_busy),
        .done             (cfg_done),
        .sram_rd_addr     (cfg_sram_rd_addr),
        .sram_rd_data     (cfg_sram_rd_data),
        .sram_wr_en       (cfg_sram_wr_en),
        .sram_wr_addr     (cfg_sram_wr_addr),
        .sram_wr_data     (cfg_sram_wr_data),
        .cfg_data         (cfg_data),
        .cfg_tile_addr    (cfg_tile_addr),
        .cfg_wr_en        (cfg_wr_en),
        .state_save       (state_save),
        .state_restore    (state_restore),
        .state_tile_addr  (state_tile_addr),
        .state_save_data  (state_save_data),
        .state_restore_data(state_restore_data)
    );

    // ============================================================
    // Clock Control
    // ============================================================
    wire fabric_clk;
    wire fabric_tick;

    rfx_clk_ctrl u_clk_ctrl (
        .wb_clk_i    (wb_clk_i),
        .user_clock2 (user_clock2),
        .rst_n       (rst_n),
        .clk_sel     (reg_ctrl[4]),  // bit 4 of CTRL = clock select
        .rate_div_0  (reg_rate_div0[15:0]),
        .rate_div_1  (reg_rate_div1[15:0]),
        .rate_div_2  (reg_rate_div2[15:0]),
        .rate_div_3  (reg_rate_div3[15:0]),
        .ctx_id      (reg_ctx_sel[1:0]),
        .fabric_clk  (fabric_clk),
        .fabric_tick (fabric_tick)
    );

    // ============================================================
    // IRQ Controller
    // ============================================================
    wire irq_can_rx;
    wire irq_fault;

    rfx_irq_ctrl u_irq_ctrl (
        .clk            (wb_clk_i),
        .rst_n          (rst_n),
        .irq_exec_done  (cfg_done),
        .irq_fault      (irq_fault),
        .irq_can_rx     (irq_can_rx),
        .irq_watchdog   (1'b0),        // watchdog not yet implemented
        .irq_en         (reg_irq_en),
        .irq_flags_clr  (reg_irq_flags_clr),
        .irq_flags      (reg_irq_flags_in),
        .user_irq       (irq)
    );

    // ============================================================
    // Status register assembly
    // ============================================================
    assign reg_status = {
        28'd0,
        reg_ctx_sel[1:0],   // [3:2] current context ID
        cfg_busy,            // [1] context switch busy
        reg_ctrl[`RFX_CTRL_ENABLE] // [0] running
    };

    // ============================================================
    // Tile Grid
    // ============================================================
    wire [511:0] fabric_in;
    wire [511:0] fabric_out;
    wire [4*20-1:0] all_cmp_flags;
    wire [4:0]  all_iter_busy;
    wire [4:0]  all_iter_done;
    wire [4:0]  all_iter_start;
    wire [4:0]  state_ctx_save;
    wire [4:0]  state_ctx_restore;
    wire [32*5-1:0] state_ctx_save_data_grid;
    wire [32*5-1:0] state_ctx_restore_data_grid;

    rfx_grid u_grid (
        .clk                   (wb_clk_i),
        .rst_n                 (rst_n),
        .cfg_data              (cfg_data),
        .cfg_tile_addr         (cfg_tile_addr),
        .cfg_wr_en             (cfg_wr_en),
        .fabric_in             (fabric_in),
        .fabric_out            (fabric_out),
        .all_cmp_flags         (all_cmp_flags),
        .all_iter_busy         (all_iter_busy),
        .all_iter_done         (all_iter_done),
        .all_iter_start        (all_iter_start),
        .state_ctx_save        (state_ctx_save),
        .state_ctx_restore     (state_ctx_restore),
        .state_ctx_save_data   (state_ctx_save_data_grid),
        .state_ctx_restore_data(state_ctx_restore_data_grid)
    );

    // ITER start: unused for now (triggered by fabric tick)
    assign all_iter_start = 5'd0;

    // State save/restore: driven by config controller
    // Map config controller's per-tile interface to grid's vector interface
    assign state_ctx_save    = {5{state_save}};
    assign state_ctx_restore = {5{state_restore}};
    assign state_ctx_restore_data_grid = {5{state_restore_data}};
    // state_save_data: pick from grid based on state_tile_addr
    // Simplified: use first tile's data (config controller sequences through tiles)
    assign state_save_data = state_ctx_save_data_grid[31:0];

    // ============================================================
    // Peripheral Bank
    // ============================================================
    wire [511:0] periph_to_fabric;
    wire [511:0] fabric_to_periph;

    rfx_periph_bank u_periph_bank (
        .clk             (wb_clk_i),
        .rst_n           (rst_n),
        .periph_wr_en    (periph_wr_en),
        .periph_addr     ({2'd0, periph_addr}),
        .periph_wr_data  (periph_wr_data),
        .periph_rd_data  (periph_rd_data),
        .io_in           (io_in),
        .io_out          (io_out),
        .io_oeb          (io_oeb),
        .fabric_to_periph(fabric_to_periph),
        .periph_to_fabric(periph_to_fabric),
        .irq_can_rx      (irq_can_rx),
        .irq_fault       (irq_fault)
    );

    // ============================================================
    // Fabric I/O — connect grid to peripherals and external
    // ============================================================
    // Fabric input: mix of peripheral outputs and WB fabric I/O writes
    assign fabric_in = periph_to_fabric; // peripherals feed into grid
    assign fabric_to_periph = fabric_out; // grid feeds into peripherals

    // ============================================================
    // Fabric I/O registers (WB accessible)
    // ============================================================
    // fio_rd_data: read from fabric_out based on fio_addr
    assign fio_rd_data = fabric_out[32*fio_addr[3:0] +: 32];

    // ============================================================
    // Logic Analyzer — expose status and debug signals
    // ============================================================
    assign la_data_out = {
        reg_ctrl[7:0],              // [127:120]
        reg_status[7:0],            // [119:112]
        reg_irq_flags_in[7:0],      // [111:104]
        cfg_tile_addr,               // [103:96]
        3'd0, all_iter_busy,         // [95:88]
        3'd0, all_iter_done,         // [87:80]
        cfg_busy,                    // [79]
        cfg_done,                    // [78]
        fabric_tick,                 // [77]
        77'd0                        // [76:0] reserved
    };

endmodule
`default_nettype wire
