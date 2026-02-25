// SPDX-License-Identifier: Apache-2.0
// RFX-1 Full Grid — 8 columns x 5 rows = 40 tiles
`default_nettype none
`include "rfx_pkg.v"

module rfx_grid (
    input  wire        clk,
    input  wire        rst_n,

    // Config interface (from config controller)
    input  wire [75:0] cfg_data,
    input  wire [7:0]  cfg_tile_addr,    // linear tile address (0–39)
    input  wire        cfg_wr_en,

    // Fabric I/O (16 x 32-bit channels)
    input  wire [511:0] fabric_in,
    output wire [511:0] fabric_out,

    // Aggregate tile-specific ports
    output wire [4*20-1:0]  all_cmp_flags,     // 20 COMPUTE tiles (4 cols x 5 rows)
    output wire [5-1:0]     all_iter_busy,      // 5 ITER tiles (col 7)
    output wire [5-1:0]     all_iter_done,
    input  wire [5-1:0]     all_iter_start,

    // STATE context interface (5 tiles)
    input  wire [5-1:0]     state_ctx_save,
    input  wire [5-1:0]     state_ctx_restore,
    output wire [32*5-1:0]  state_ctx_save_data,
    input  wire [32*5-1:0]  state_ctx_restore_data
);

    // ============================================================
    // Column tile type mapping
    // ============================================================
    // Col 0,2,4,6 → COMPUTE(0)
    // Col 1       → SELECT(2)
    // Col 3       → MULTIPLY(1)
    // Col 5       → STATE(3)
    // Col 7       → ITER(4)

    // ============================================================
    // Inter-column E/W wires
    // ============================================================
    wire [32*`RFX_NUM_ROWS-1:0] col_out_east [0:`RFX_NUM_COLS-1];
    wire [32*`RFX_NUM_ROWS-1:0] col_out_west [0:`RFX_NUM_COLS-1];

    // H-bus per row — need per-column data aggregated per row
    wire [32*`RFX_NUM_ROWS-1:0] col_hbus_drv_data [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_hbus_drv_en   [0:`RFX_NUM_COLS-1];
    wire [2*`RFX_NUM_ROWS-1:0]  col_hbus_seg_sel  [0:`RFX_NUM_COLS-1];

    // H-bus segment data per row (output from hbus arbitration)
    wire [63:0] hbus_row_data [0:`RFX_NUM_ROWS-1];

    // Concatenated hbus data for all rows (passed to columns)
    wire [64*`RFX_NUM_ROWS-1:0] hbus_all_rows;

    // Per-column tile-specific ports
    wire [4*`RFX_NUM_ROWS-1:0]  col_cmp_flags      [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_iter_busy       [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_iter_done       [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_iter_start      [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_ctx_save        [0:`RFX_NUM_COLS-1];
    wire [`RFX_NUM_ROWS-1:0]    col_ctx_restore     [0:`RFX_NUM_COLS-1];
    wire [32*`RFX_NUM_ROWS-1:0] col_ctx_save_data   [0:`RFX_NUM_COLS-1];
    wire [32*`RFX_NUM_ROWS-1:0] col_ctx_restore_data_w [0:`RFX_NUM_COLS-1];

    // ============================================================
    // Address decode: linear → (col, row)
    // ============================================================
    // Proper div/mod by 5 using subtraction chain
    reg [3:0] decoded_col;
    reg [3:0] decoded_row;
    reg [7:0] tile_addr_rem;
    always @(*) begin
        tile_addr_rem = cfg_tile_addr;
        decoded_col = 4'd0;
        decoded_row = 4'd0;
        if (tile_addr_rem >= 8'd35)      begin decoded_col = 4'd7; decoded_row = tile_addr_rem[3:0] - 4'd3; end
        else if (tile_addr_rem >= 8'd30) begin decoded_col = 4'd6; decoded_row = tile_addr_rem - 8'd30; end
        else if (tile_addr_rem >= 8'd25) begin decoded_col = 4'd5; decoded_row = tile_addr_rem - 8'd25; end
        else if (tile_addr_rem >= 8'd20) begin decoded_col = 4'd4; decoded_row = tile_addr_rem - 8'd20; end
        else if (tile_addr_rem >= 8'd15) begin decoded_col = 4'd3; decoded_row = tile_addr_rem - 8'd15; end
        else if (tile_addr_rem >= 8'd10) begin decoded_col = 4'd2; decoded_row = tile_addr_rem - 8'd10; end
        else if (tile_addr_rem >= 8'd5)  begin decoded_col = 4'd1; decoded_row = tile_addr_rem - 8'd5; end
        else                             begin decoded_col = 4'd0; decoded_row = tile_addr_rem[3:0]; end
    end

    // ============================================================
    // Fabric I/O edge wiring
    // ============================================================
    // Channels 0-4 (160 bits) -> col 0 west inputs (rows 0-4)
    // Channels 5-9 (160 bits) -> col 7 east inputs (rows 0-4)
    // Remaining channels 10-15 (192 bits) -> unused, zero-padded
    wire [32*`RFX_NUM_ROWS-1:0] col0_in_west  = fabric_in[32*`RFX_NUM_ROWS-1:0];
    wire [32*`RFX_NUM_ROWS-1:0] col7_in_east  = fabric_in[32*2*`RFX_NUM_ROWS-1:32*`RFX_NUM_ROWS];

    // Column 0: COMPUTE
    rfx_col_compute u_col0 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[1]), .in_west(col0_in_west),
        .out_east(col_out_east[0]), .out_west(col_out_west[0]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[0]),
        .hbus_drv_en(col_hbus_drv_en[0]),
        .hbus_seg_sel(col_hbus_seg_sel[0]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd0)),
        .col_cmp_flags(col_cmp_flags[0]),
        .col_iter_busy(col_iter_busy[0]),
        .col_iter_done(col_iter_done[0]),
        .col_iter_start(col_iter_start[0]),
        .col_ctx_save(col_ctx_save[0]),
        .col_ctx_restore(col_ctx_restore[0]),
        .col_ctx_save_data(col_ctx_save_data[0]),
        .col_ctx_restore_data(col_ctx_restore_data_w[0])
    );

    // Column 1: SELECT
    rfx_col_select u_col1 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[2]), .in_west(col_out_east[0]),
        .out_east(col_out_east[1]), .out_west(col_out_west[1]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[1]),
        .hbus_drv_en(col_hbus_drv_en[1]),
        .hbus_seg_sel(col_hbus_seg_sel[1]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd1)),
        .col_cmp_flags(col_cmp_flags[1]),
        .col_iter_busy(col_iter_busy[1]),
        .col_iter_done(col_iter_done[1]),
        .col_iter_start(col_iter_start[1]),
        .col_ctx_save(col_ctx_save[1]),
        .col_ctx_restore(col_ctx_restore[1]),
        .col_ctx_save_data(col_ctx_save_data[1]),
        .col_ctx_restore_data(col_ctx_restore_data_w[1])
    );

    // Column 2: COMPUTE
    rfx_col_compute u_col2 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[3]), .in_west(col_out_east[1]),
        .out_east(col_out_east[2]), .out_west(col_out_west[2]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[2]),
        .hbus_drv_en(col_hbus_drv_en[2]),
        .hbus_seg_sel(col_hbus_seg_sel[2]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd2)),
        .col_cmp_flags(col_cmp_flags[2]),
        .col_iter_busy(col_iter_busy[2]),
        .col_iter_done(col_iter_done[2]),
        .col_iter_start(col_iter_start[2]),
        .col_ctx_save(col_ctx_save[2]),
        .col_ctx_restore(col_ctx_restore[2]),
        .col_ctx_save_data(col_ctx_save_data[2]),
        .col_ctx_restore_data(col_ctx_restore_data_w[2])
    );

    // Column 3: MULTIPLY
    rfx_col_multiply u_col3 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[4]), .in_west(col_out_east[2]),
        .out_east(col_out_east[3]), .out_west(col_out_west[3]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[3]),
        .hbus_drv_en(col_hbus_drv_en[3]),
        .hbus_seg_sel(col_hbus_seg_sel[3]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd3)),
        .col_cmp_flags(col_cmp_flags[3]),
        .col_iter_busy(col_iter_busy[3]),
        .col_iter_done(col_iter_done[3]),
        .col_iter_start(col_iter_start[3]),
        .col_ctx_save(col_ctx_save[3]),
        .col_ctx_restore(col_ctx_restore[3]),
        .col_ctx_save_data(col_ctx_save_data[3]),
        .col_ctx_restore_data(col_ctx_restore_data_w[3])
    );

    // Column 4: COMPUTE
    rfx_col_compute u_col4 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[5]), .in_west(col_out_east[3]),
        .out_east(col_out_east[4]), .out_west(col_out_west[4]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[4]),
        .hbus_drv_en(col_hbus_drv_en[4]),
        .hbus_seg_sel(col_hbus_seg_sel[4]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd4)),
        .col_cmp_flags(col_cmp_flags[4]),
        .col_iter_busy(col_iter_busy[4]),
        .col_iter_done(col_iter_done[4]),
        .col_iter_start(col_iter_start[4]),
        .col_ctx_save(col_ctx_save[4]),
        .col_ctx_restore(col_ctx_restore[4]),
        .col_ctx_save_data(col_ctx_save_data[4]),
        .col_ctx_restore_data(col_ctx_restore_data_w[4])
    );

    // Column 5: STATE
    rfx_col_state u_col5 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[6]), .in_west(col_out_east[4]),
        .out_east(col_out_east[5]), .out_west(col_out_west[5]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[5]),
        .hbus_drv_en(col_hbus_drv_en[5]),
        .hbus_seg_sel(col_hbus_seg_sel[5]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd5)),
        .col_cmp_flags(col_cmp_flags[5]),
        .col_iter_busy(col_iter_busy[5]),
        .col_iter_done(col_iter_done[5]),
        .col_iter_start(col_iter_start[5]),
        .col_ctx_save(col_ctx_save[5]),
        .col_ctx_restore(col_ctx_restore[5]),
        .col_ctx_save_data(col_ctx_save_data[5]),
        .col_ctx_restore_data(col_ctx_restore_data_w[5])
    );

    // Column 6: COMPUTE
    rfx_col_compute u_col6 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col_out_west[7]), .in_west(col_out_east[5]),
        .out_east(col_out_east[6]), .out_west(col_out_west[6]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[6]),
        .hbus_drv_en(col_hbus_drv_en[6]),
        .hbus_seg_sel(col_hbus_seg_sel[6]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd6)),
        .col_cmp_flags(col_cmp_flags[6]),
        .col_iter_busy(col_iter_busy[6]),
        .col_iter_done(col_iter_done[6]),
        .col_iter_start(col_iter_start[6]),
        .col_ctx_save(col_ctx_save[6]),
        .col_ctx_restore(col_ctx_restore[6]),
        .col_ctx_save_data(col_ctx_save_data[6]),
        .col_ctx_restore_data(col_ctx_restore_data_w[6])
    );

    // Column 7: ITER
    rfx_col_iter u_col7 (
        .clk(clk), .rst_n(rst_n),
        .in_east(col7_in_east), .in_west(col_out_east[6]),
        .out_east(col_out_east[7]), .out_west(col_out_west[7]),
        .hbus_in(hbus_all_rows),
        .hbus_drv_data(col_hbus_drv_data[7]),
        .hbus_drv_en(col_hbus_drv_en[7]),
        .hbus_seg_sel(col_hbus_seg_sel[7]),
        .cfg_data(cfg_data), .cfg_row_addr(decoded_row),
        .cfg_wr_en(cfg_wr_en & (decoded_col == 4'd7)),
        .col_cmp_flags(col_cmp_flags[7]),
        .col_iter_busy(col_iter_busy[7]),
        .col_iter_done(col_iter_done[7]),
        .col_iter_start(col_iter_start[7]),
        .col_ctx_save(col_ctx_save[7]),
        .col_ctx_restore(col_ctx_restore[7]),
        .col_ctx_save_data(col_ctx_save_data[7]),
        .col_ctx_restore_data(col_ctx_restore_data_w[7])
    );

    // ============================================================
    // H-bus instantiation — 5 rows
    // Each row gets drive data from all 8 columns at that row
    // ============================================================
    genvar rr;
    generate
        for (rr = 0; rr < `RFX_NUM_ROWS; rr = rr + 1) begin : gen_hbus_row
            wire [32*`RFX_NUM_COLS-1:0] row_hbus_drv_data;
            wire [`RFX_NUM_COLS-1:0]    row_hbus_drv_en;
            wire [2*`RFX_NUM_COLS-1:0]  row_hbus_seg_sel;

            // Gather per-row signals from all columns
            genvar cc;
            for (cc = 0; cc < `RFX_NUM_COLS; cc = cc + 1) begin : gen_hbus_gather
                assign row_hbus_drv_data[32*cc +: 32] = col_hbus_drv_data[cc][32*rr +: 32];
                assign row_hbus_drv_en[cc]            = col_hbus_drv_en[cc][rr];
                assign row_hbus_seg_sel[2*cc +: 2]    = col_hbus_seg_sel[cc][2*rr +: 2];
            end

            rfx_hbus #(.NUM_COLS(`RFX_NUM_COLS)) u_hbus_row (
                .clk          (clk),
                .rst_n        (rst_n),
                .tile_to_hbus (row_hbus_drv_data),
                .hbus_drv_en  (row_hbus_drv_en),
                .hbus_seg_sel (row_hbus_seg_sel),
                .hbus_data    (hbus_row_data[rr])
            );
        end
    endgenerate

    // Pack per-row hbus data into concatenated vector for columns
    genvar hr;
    generate
        for (hr = 0; hr < `RFX_NUM_ROWS; hr = hr + 1) begin : gen_hbus_pack
            assign hbus_all_rows[64*hr +: 64] = hbus_row_data[hr];
        end
    endgenerate

    // ============================================================
    // Fabric I/O — output from edge tiles
    // ============================================================
    // Channels 0-4: col 0 out_west (rows 0-4)
    // Channels 5-9: col 7 out_east (rows 0-4)
    // Channels 10-15: zero-padded
    assign fabric_out[32*`RFX_NUM_ROWS-1:0]              = col_out_west[0];
    assign fabric_out[32*2*`RFX_NUM_ROWS-1:32*`RFX_NUM_ROWS] = col_out_east[7];
    assign fabric_out[511:32*2*`RFX_NUM_ROWS]             = {(512-32*2*`RFX_NUM_ROWS){1'b0}};

    // ============================================================
    // Aggregate tile-specific ports
    // ============================================================
    // COMPUTE flags: columns 0,2,4,6 (4 COMPUTE columns x 5 rows = 20 tiles)
    assign all_cmp_flags = {
        col_cmp_flags[6],  col_cmp_flags[4],
        col_cmp_flags[2],  col_cmp_flags[0]
    };

    // ITER: column 7
    assign all_iter_busy = col_iter_busy[7];
    assign all_iter_done = col_iter_done[7];
    assign col_iter_start[7] = all_iter_start;

    // Default ITER start for non-ITER columns
    genvar ci;
    generate
        for (ci = 0; ci < 7; ci = ci + 1) begin : gen_iter_def
            assign col_iter_start[ci] = {`RFX_NUM_ROWS{1'b0}};
        end
    endgenerate

    // STATE context: column 5 only (1 STATE column x 5 rows = 5 tiles)
    assign state_ctx_save_data = col_ctx_save_data[5];
    assign col_ctx_save[5]     = state_ctx_save;
    assign col_ctx_restore[5]  = state_ctx_restore;
    assign col_ctx_restore_data_w[5] = state_ctx_restore_data;

    // Default context signals for non-STATE columns
    genvar cs;
    generate
        for (cs = 0; cs < `RFX_NUM_COLS; cs = cs + 1) begin : gen_ctx_def
            if (cs != 5) begin : gen_nostate
                assign col_ctx_save[cs]            = {`RFX_NUM_ROWS{1'b0}};
                assign col_ctx_restore[cs]         = {`RFX_NUM_ROWS{1'b0}};
                assign col_ctx_restore_data_w[cs]  = {32*`RFX_NUM_ROWS{1'b0}};
            end
        end
    endgenerate

endmodule
`default_nettype wire
