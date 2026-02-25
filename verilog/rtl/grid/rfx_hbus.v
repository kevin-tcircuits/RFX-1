// SPDX-License-Identifier: Apache-2.0
// RFX-1 Horizontal Bus — 2 segments, mux-OR arbitration (per row)
`default_nettype none
`include "rfx_pkg.v"

module rfx_hbus #(
    parameter NUM_COLS = `RFX_NUM_COLS
)(
    input  wire        clk,
    input  wire        rst_n,

    // Inputs from tiles (one per column)
    input  wire [32*NUM_COLS-1:0] tile_to_hbus,   // col[i] = [32*i+31:32*i]
    input  wire [NUM_COLS-1:0]    hbus_drv_en,     // drive enable per column
    input  wire [2*NUM_COLS-1:0]  hbus_seg_sel,    // 2-bit segment select per col (bit[0] used)

    // Output: 2 segments x 32 bits
    output wire [63:0] hbus_data                    // seg[i] = [32*i+31:32*i]
);

    // Mux-OR: for each segment, OR all columns driving that segment
    reg [31:0] seg [0:`RFX_BUS_SEGS-1];

    integer c;
    integer s;
    always @(*) begin
        for (s = 0; s < `RFX_BUS_SEGS; s = s + 1)
            seg[s] = 32'd0;

        for (c = 0; c < NUM_COLS; c = c + 1) begin
            if (hbus_drv_en[c]) begin
                // Use bit[0] of seg_sel to select between 2 segments
                if (hbus_seg_sel[2*c])
                    seg[1] = seg[1] | tile_to_hbus[32*c +: 32];
                else
                    seg[0] = seg[0] | tile_to_hbus[32*c +: 32];
            end
        end
    end

    assign hbus_data[31:0]  = seg[0];
    assign hbus_data[63:32] = seg[1];

endmodule
`default_nettype wire
