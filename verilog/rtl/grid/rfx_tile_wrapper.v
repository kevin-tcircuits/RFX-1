// SPDX-License-Identifier: Apache-2.0
// RFX-1 Tile Wrapper — parameterized tile + routing instantiation
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_wrapper #(
    parameter TILE_TYPE = 0  // 0=COMPUTE,1=MULTIPLY,2=SELECT,3=STATE,4=ITER
)(
    input  wire        clk,
    input  wire        rst_n,

    // Routing neighbor connections
    input  wire [31:0] in_north,
    input  wire [31:0] in_south,
    input  wire [31:0] in_east,
    input  wire [31:0] in_west,
    input  wire [31:0] in_hbus,
    input  wire [31:0] in_vbus,
    output wire [31:0] out_north,
    output wire [31:0] out_south,
    output wire [31:0] out_east,
    output wire [31:0] out_west,
    output wire [31:0] out_hbus,
    output wire [31:0] out_vbus,

    // Config interface
    input  wire [75:0] cfg_data,
    input  wire        cfg_wr_en,

    // Tile-specific ports
    output wire [3:0]  cmp_flags,         // COMPUTE only
    output wire        iter_busy,         // ITER only
    output wire        iter_done,         // ITER only
    input  wire        iter_start,        // ITER only
    input  wire        ctx_save,          // STATE only
    input  wire        ctx_restore,       // STATE only
    output wire [31:0] ctx_save_data,     // STATE only
    input  wire [31:0] ctx_restore_data,  // STATE only

    // Bus config outputs (extracted from routing config for column/grid use)
    output wire        hbus_drv_en_o,
    output wire [1:0]  hbus_seg_sel_o,
    output wire        vbus_drv_en_o,
    output wire [1:0]  vbus_seg_sel_o
);

    // ============================================================
    // Config register — latched on cfg_wr_en
    // ============================================================
    reg [75:0] cfg_reg;
    always @(posedge clk) begin
        if (!rst_n)
            cfg_reg <= 76'd0;
        else if (cfg_wr_en)
            cfg_reg <= cfg_data;
    end

    // Split config: lower 32 bits = routing, upper 44 bits = tile
    wire [31:0] cfg_routing = cfg_reg[31:0];
    wire [43:0] cfg_tile    = cfg_reg[75:32];

    // ============================================================
    // Routing block
    // ============================================================
    wire [31:0] tile_result;
    wire [31:0] mux_a_out, mux_b_out, mux_c_out;

    rfx_routing_block u_routing (
        .clk        (clk),
        .rst_n      (rst_n),
        .in_north   (in_north),
        .in_south   (in_south),
        .in_east    (in_east),
        .in_west    (in_west),
        .in_hbus    (in_hbus),
        .in_vbus    (in_vbus),
        .tile_out   (tile_result),
        .mux_a_out  (mux_a_out),
        .mux_b_out  (mux_b_out),
        .mux_c_out  (mux_c_out),
        .out_north  (out_north),
        .out_south  (out_south),
        .out_east   (out_east),
        .out_west   (out_west),
        .out_hbus   (out_hbus),
        .out_vbus   (out_vbus),
        .cfg_routing(cfg_routing)
    );

    // ============================================================
    // Default assignments for unused tile-specific ports
    // ============================================================
    // These will be overridden by generate blocks below
    wire [3:0]  tile_cmp_flags;
    wire        tile_iter_busy;
    wire        tile_iter_done;
    wire [31:0] tile_ctx_save_data;

    // ============================================================
    // Tile instantiation via generate
    // ============================================================

    generate
        if (TILE_TYPE == `RFX_TILE_COMPUTE) begin : gen_compute
            rfx_tile_compute u_tile (
                .clk          (clk),
                .rst_n        (rst_n),
                .data_a       (mux_a_out),
                .data_b       (mux_b_out),
                .result       (tile_result),
                .cmp_flags    (tile_cmp_flags),
                .cfg_opcode   (cfg_tile[3:0]),
                .cfg_cmp_mode (cfg_tile[6:4]),
                .cfg_shift_amt(cfg_tile[11:7]),
                .cfg_sat_en   (cfg_tile[12]),
                .cfg_abs_out  (cfg_tile[13]),
                .tile_en      (cfg_tile[14])
            );
            assign tile_iter_busy     = 1'b0;
            assign tile_iter_done     = 1'b0;
            assign tile_ctx_save_data = 32'd0;
        end
        else if (TILE_TYPE == `RFX_TILE_MULTIPLY) begin : gen_multiply
            rfx_tile_multiply u_tile (
                .clk          (clk),
                .rst_n        (rst_n),
                .data_a       (mux_a_out),
                .data_b       (mux_b_out),
                .result       (tile_result),
                .cfg_mode     (cfg_tile[1:0]),
                .cfg_const    (cfg_tile[17:2]),
                .cfg_q16_shift(cfg_tile[18]),
                .cfg_acc_clear(cfg_tile[19]),
                .tile_en      (cfg_tile[20])
            );
            assign tile_cmp_flags     = 4'd0;
            assign tile_iter_busy     = 1'b0;
            assign tile_iter_done     = 1'b0;
            assign tile_ctx_save_data = 32'd0;
        end
        else if (TILE_TYPE == `RFX_TILE_SELECT) begin : gen_select
            rfx_tile_select u_tile (
                .clk        (clk),
                .rst_n      (rst_n),
                .data_in0   (mux_a_out),
                .data_in1   (mux_b_out),
                .data_in2   (mux_c_out),
                .data_in3   (32'd0),       // 4th input: can extend via routing
                .cond       (mux_c_out[1:0]),
                .result     (tile_result),
                .cfg_mode   (cfg_tile[1:0]),
                .cfg_invert (cfg_tile[2]),
                .tile_en    (cfg_tile[3])
            );
            assign tile_cmp_flags     = 4'd0;
            assign tile_iter_busy     = 1'b0;
            assign tile_iter_done     = 1'b0;
            assign tile_ctx_save_data = 32'd0;
        end
        else if (TILE_TYPE == `RFX_TILE_STATE) begin : gen_state
            rfx_tile_state u_tile (
                .clk             (clk),
                .rst_n           (rst_n),
                .data_in         (mux_a_out),
                .write_en        (mux_b_out[0]),
                .data_out        (tile_result),
                .cfg_mode        (cfg_tile[1:0]),
                .cfg_reg_sel     (cfg_tile[3:2]),
                .cfg_inc_val     (cfg_tile[11:4]),
                .tile_en         (cfg_tile[12]),
                .ctx_save        (ctx_save),
                .ctx_restore     (ctx_restore),
                .ctx_save_data   (tile_ctx_save_data),
                .ctx_restore_data(ctx_restore_data)
            );
            assign tile_cmp_flags = 4'd0;
            assign tile_iter_busy = 1'b0;
            assign tile_iter_done = 1'b0;
        end
        else if (TILE_TYPE == `RFX_TILE_ITER) begin : gen_iter
            rfx_tile_iter u_tile (
                .clk          (clk),
                .rst_n        (rst_n),
                .data_a       (mux_a_out),
                .data_b       (mux_b_out),
                .start        (iter_start),
                .result       (tile_result),
                .remainder    (),            // remainder accessible via routing
                .busy         (tile_iter_busy),
                .done         (tile_iter_done),
                .cfg_mode     (cfg_tile[2:0]),
                .cfg_const    (cfg_tile[34:3]),
                .cfg_shift_amt(cfg_tile[39:35]),
                .cfg_mod_out  (cfg_tile[40]),
                .tile_en      (cfg_tile[41])
            );
            assign tile_cmp_flags     = 4'd0;
            assign tile_ctx_save_data = 32'd0;
        end
        else begin : gen_default
            assign tile_result        = 32'd0;
            assign tile_cmp_flags     = 4'd0;
            assign tile_iter_busy     = 1'b0;
            assign tile_iter_done     = 1'b0;
            assign tile_ctx_save_data = 32'd0;
        end
    endgenerate

    // Output assignments
    assign cmp_flags     = tile_cmp_flags;
    assign iter_busy     = tile_iter_busy;
    assign iter_done     = tile_iter_done;
    assign ctx_save_data = tile_ctx_save_data;

    // Bus config extraction from routing config register
    assign hbus_drv_en_o  = cfg_routing[`RFX_RCFG_HBUS_DRV];
    assign hbus_seg_sel_o = cfg_routing[`RFX_RCFG_HBUS_SEG];
    assign vbus_drv_en_o  = cfg_routing[`RFX_RCFG_VBUS_DRV];
    assign vbus_seg_sel_o = cfg_routing[`RFX_RCFG_VBUS_SEG];

endmodule
`default_nettype wire
