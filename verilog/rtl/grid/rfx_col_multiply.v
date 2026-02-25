// SPDX-License-Identifier: Apache-2.0
// RFX-1 Concrete Column Wrapper — MULTIPLY type
// Thin wrapper for OpenLane hardening (no parameters)
`default_nettype none
`include "rfx_pkg.v"

module rfx_col_multiply (
    input  wire        clk,
    input  wire        rst_n,

    input  wire [159:0] in_east,
    input  wire [159:0] in_west,
    output wire [159:0] out_east,
    output wire [159:0] out_west,

    input  wire [319:0] hbus_in,
    output wire [159:0]  hbus_drv_data,
    output wire [4:0]    hbus_drv_en,
    output wire [9:0]    hbus_seg_sel,

    input  wire [75:0] cfg_data,
    input  wire [3:0]  cfg_row_addr,
    input  wire        cfg_wr_en,

    output wire [19:0]  col_cmp_flags,
    output wire [4:0]   col_iter_busy,
    output wire [4:0]   col_iter_done,
    input  wire [4:0]   col_iter_start,
    input  wire [4:0]   col_ctx_save,
    input  wire [4:0]   col_ctx_restore,
    output wire [159:0] col_ctx_save_data,
    input  wire [159:0] col_ctx_restore_data
);

    rfx_column #(
        .TILE_TYPE(`RFX_TILE_MULTIPLY),
        .COL_IDX(0),
        .NUM_ROWS(5)
    ) u_col (
        .clk              (clk),
        .rst_n            (rst_n),
        .in_east          (in_east),
        .in_west          (in_west),
        .out_east         (out_east),
        .out_west         (out_west),
        .hbus_in          (hbus_in),
        .hbus_drv_data    (hbus_drv_data),
        .hbus_drv_en      (hbus_drv_en),
        .hbus_seg_sel     (hbus_seg_sel),
        .cfg_data         (cfg_data),
        .cfg_row_addr     (cfg_row_addr),
        .cfg_wr_en        (cfg_wr_en),
        .col_cmp_flags    (col_cmp_flags),
        .col_iter_busy    (col_iter_busy),
        .col_iter_done    (col_iter_done),
        .col_iter_start   (col_iter_start),
        .col_ctx_save     (col_ctx_save),
        .col_ctx_restore  (col_ctx_restore),
        .col_ctx_save_data(col_ctx_save_data),
        .col_ctx_restore_data(col_ctx_restore_data)
    );

endmodule
`default_nettype wire
