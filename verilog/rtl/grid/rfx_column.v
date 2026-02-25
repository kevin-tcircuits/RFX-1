// SPDX-License-Identifier: Apache-2.0
// RFX-1 Column Macro — 10 tile wrappers + vertical bus
`default_nettype none
`include "rfx_pkg.v"

module rfx_column #(
    parameter TILE_TYPE = 0,
    parameter COL_IDX   = 0,
    parameter NUM_ROWS  = `RFX_NUM_ROWS
)(
    input  wire        clk,
    input  wire        rst_n,

    // East/West connections to adjacent columns (per row)
    input  wire [32*NUM_ROWS-1:0] in_east,
    input  wire [32*NUM_ROWS-1:0] in_west,
    output wire [32*NUM_ROWS-1:0] out_east,
    output wire [32*NUM_ROWS-1:0] out_west,

    // H-bus connections — per row, 2 segments each (64 bits per row)
    input  wire [64*NUM_ROWS-1:0] hbus_in,               // row[i] = [64*i+63:64*i]
    output wire [32*NUM_ROWS-1:0]  hbus_drv_data,        // per-row data to hbus
    output wire [NUM_ROWS-1:0]     hbus_drv_en,           // per-row drive enable
    output wire [2*NUM_ROWS-1:0]   hbus_seg_sel,          // per-row segment select

    // Config interface
    input  wire [75:0] cfg_data,
    input  wire [3:0]  cfg_row_addr,
    input  wire        cfg_wr_en,

    // Tile-specific column-level ports
    output wire [4*NUM_ROWS-1:0]  col_cmp_flags,
    output wire [NUM_ROWS-1:0]    col_iter_busy,
    output wire [NUM_ROWS-1:0]    col_iter_done,
    input  wire [NUM_ROWS-1:0]    col_iter_start,
    input  wire [NUM_ROWS-1:0]    col_ctx_save,
    input  wire [NUM_ROWS-1:0]    col_ctx_restore,
    output wire [32*NUM_ROWS-1:0] col_ctx_save_data,
    input  wire [32*NUM_ROWS-1:0] col_ctx_restore_data
);

    // ============================================================
    // Internal wires: N/S between tiles within column
    // ============================================================
    wire [31:0] ns_south [0:NUM_ROWS]; // tile[i] out_south → ns_south[i+1]
    wire [31:0] ns_north [0:NUM_ROWS]; // tile[i] out_north → ns_north[i]

    // V-bus connections
    wire [32*NUM_ROWS-1:0] tile_to_vbus;
    wire [NUM_ROWS-1:0]    vbus_drv_en_int;
    wire [2*NUM_ROWS-1:0]  vbus_seg_sel_int;
    wire [63:0]            vbus_data;

    // Edge: no neighbor beyond row 0 (north) or row NUM_ROWS-1 (south)
    assign ns_south[0] = 32'd0;  // nothing feeding into row 0 from the "north side"
    assign ns_north[NUM_ROWS] = 32'd0;  // nothing feeding into row N-1 from "south side"

    // ============================================================
    // Tile generation
    // ============================================================
    genvar row;
    generate
        for (row = 0; row < NUM_ROWS; row = row + 1) begin : gen_row
            // Per-row config write enable
            wire row_cfg_wr = cfg_wr_en & (cfg_row_addr == row[3:0]);

            // Per-row hbus data (2 segments, 64 bits)
            wire [63:0] row_hbus = hbus_in[64*row +: 64];
            // OR 2 segments for routing block's single 32-bit hbus input
            wire [31:0] hbus_to_tile;
            assign hbus_to_tile = row_hbus[31:0] | row_hbus[63:32];

            // V-bus input to tile: same approach (2 segments)
            wire [31:0] vbus_to_tile;
            assign vbus_to_tile = vbus_data[31:0] | vbus_data[63:32];

            rfx_tile_wrapper #(
                .TILE_TYPE(TILE_TYPE)
            ) u_tile (
                .clk        (clk),
                .rst_n      (rst_n),
                // Routing
                .in_north   (ns_south[row]),
                .in_south   (ns_north[row + 1]),
                .in_east    (in_east[32*row +: 32]),
                .in_west    (in_west[32*row +: 32]),
                .in_hbus    (hbus_to_tile),
                .in_vbus    (vbus_to_tile),
                .out_north  (ns_north[row]),
                .out_south  (ns_south[row + 1]),
                .out_east   (out_east[32*row +: 32]),
                .out_west   (out_west[32*row +: 32]),
                .out_hbus   (hbus_drv_data[32*row +: 32]),
                .out_vbus   (tile_to_vbus[32*row +: 32]),
                // Config
                .cfg_data   (cfg_data),
                .cfg_wr_en  (row_cfg_wr),
                // Tile-specific
                .cmp_flags       (col_cmp_flags[4*row +: 4]),
                .iter_busy       (col_iter_busy[row]),
                .iter_done       (col_iter_done[row]),
                .iter_start      (col_iter_start[row]),
                .ctx_save        (col_ctx_save[row]),
                .ctx_restore     (col_ctx_restore[row]),
                .ctx_save_data   (col_ctx_save_data[32*row +: 32]),
                .ctx_restore_data(col_ctx_restore_data[32*row +: 32]),
                // Bus config outputs
                .hbus_drv_en_o  (hbus_drv_en[row]),
                .hbus_seg_sel_o (hbus_seg_sel[2*row +: 2]),
                .vbus_drv_en_o  (vbus_drv_en_int[row]),
                .vbus_seg_sel_o (vbus_seg_sel_int[2*row +: 2])
            );
        end
    endgenerate

    // ============================================================
    // Vertical bus instance
    // ============================================================
    rfx_vbus #(
        .NUM_ROWS(NUM_ROWS)
    ) u_vbus (
        .clk          (clk),
        .rst_n        (rst_n),
        .tile_to_vbus (tile_to_vbus),
        .vbus_drv_en  (vbus_drv_en_int),
        .vbus_seg_sel (vbus_seg_sel_int),
        .vbus_data    (vbus_data)
    );

endmodule
`default_nettype wire
