// SPDX-License-Identifier: Apache-2.0
// RFX-1 Per-Tile Routing Block (~1800 gates)
// 3 input muxes (A/B/C) feed tile inputs; tile_out fans out to
// N/S/E/W + Hbus/Vbus gated by config enables. Bypass mode routes
// mux_a_out directly to outputs, skipping the tile datapath.

`default_nettype none
`include "rfx_pkg.v"

module rfx_routing_block (
    input  wire        clk,
    input  wire        rst_n,

    // Neighbor inputs (from adjacent tiles/edge)
    input  wire [31:0] in_north,
    input  wire [31:0] in_south,
    input  wire [31:0] in_east,
    input  wire [31:0] in_west,
    input  wire [31:0] in_hbus,
    input  wire [31:0] in_vbus,

    // Tile datapath interface
    input  wire [31:0] tile_out,      // result from tile
    output wire [31:0] mux_a_out,     // to tile input A
    output wire [31:0] mux_b_out,     // to tile input B
    output wire [31:0] mux_c_out,     // to tile input C

    // Outputs to neighbors
    output wire [31:0] out_north,
    output wire [31:0] out_south,
    output wire [31:0] out_east,
    output wire [31:0] out_west,
    output wire [31:0] out_hbus,
    output wire [31:0] out_vbus,

    // Configuration (32 bits loaded from config controller)
    input  wire [31:0] cfg_routing
);

    // ============================================================
    // Config field extraction
    // ============================================================
    wire [2:0] mux_a_sel   = cfg_routing[`RFX_RCFG_MUX_A_SEL];
    wire [2:0] mux_b_sel   = cfg_routing[`RFX_RCFG_MUX_B_SEL];
    wire [2:0] mux_c_sel   = cfg_routing[`RFX_RCFG_MUX_C_SEL];
    wire       hbus_drv    = cfg_routing[`RFX_RCFG_HBUS_DRV];
    wire       vbus_drv    = cfg_routing[`RFX_RCFG_VBUS_DRV];
    wire       bypass_en   = cfg_routing[`RFX_RCFG_BYPASS_EN];
    wire [3:0] out_dir_en  = cfg_routing[`RFX_RCFG_OUT_DIR_EN];
    wire [1:0] hbus_seg    = cfg_routing[`RFX_RCFG_HBUS_SEG];
    wire [1:0] vbus_seg    = cfg_routing[`RFX_RCFG_VBUS_SEG];
    wire [2:0] mux_reg_en  = cfg_routing[`RFX_RCFG_MUX_REG_EN];

    // ============================================================
    // Input muxes A, B, C
    // ============================================================
    rfx_routing_mux8 u_mux_a (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_north (in_north),
        .in_south (in_south),
        .in_east  (in_east),
        .in_west  (in_west),
        .in_hbus  (in_hbus),
        .in_vbus  (in_vbus),
        .in_local (tile_out),
        .sel      (mux_a_sel),
        .reg_en   (mux_reg_en[0]),
        .out      (mux_a_out)
    );

    rfx_routing_mux8 u_mux_b (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_north (in_north),
        .in_south (in_south),
        .in_east  (in_east),
        .in_west  (in_west),
        .in_hbus  (in_hbus),
        .in_vbus  (in_vbus),
        .in_local (tile_out),
        .sel      (mux_b_sel),
        .reg_en   (mux_reg_en[1]),
        .out      (mux_b_out)
    );

    rfx_routing_mux8 u_mux_c (
        .clk      (clk),
        .rst_n    (rst_n),
        .in_north (in_north),
        .in_south (in_south),
        .in_east  (in_east),
        .in_west  (in_west),
        .in_hbus  (in_hbus),
        .in_vbus  (in_vbus),
        .in_local (tile_out),
        .sel      (mux_c_sel),
        .reg_en   (mux_reg_en[2]),
        .out      (mux_c_out)
    );

    // ============================================================
    // Output fan-out logic
    // ============================================================
    wire [31:0] fan_out_data = bypass_en ? mux_a_out : tile_out;

    assign out_north = out_dir_en[`RFX_DIR_NORTH] ? fan_out_data : 32'd0;
    assign out_south = out_dir_en[`RFX_DIR_SOUTH] ? fan_out_data : 32'd0;
    assign out_east  = out_dir_en[`RFX_DIR_EAST]  ? fan_out_data : 32'd0;
    assign out_west  = out_dir_en[`RFX_DIR_WEST]  ? fan_out_data : 32'd0;
    assign out_hbus  = hbus_drv                    ? fan_out_data : 32'd0;
    assign out_vbus  = vbus_drv                    ? fan_out_data : 32'd0;

endmodule

`default_nettype wire
