// SPDX-License-Identifier: Apache-2.0
// RFX-1 Vertical Bus — 2 segments, mux-OR arbitration (per column)
`default_nettype none
`include "rfx_pkg.v"

module rfx_vbus #(
    parameter NUM_ROWS = `RFX_NUM_ROWS
)(
    input  wire        clk,
    input  wire        rst_n,

    // Inputs from tiles (one per row)
    input  wire [32*NUM_ROWS-1:0] tile_to_vbus,   // row[i] = [32*i+31:32*i]
    input  wire [NUM_ROWS-1:0]    vbus_drv_en,     // drive enable per row
    input  wire [2*NUM_ROWS-1:0]  vbus_seg_sel,    // 2-bit segment select per row (bit[0] used)

    // Output: 2 segments x 32 bits
    output wire [63:0] vbus_data                    // seg[i] = [32*i+31:32*i]
);

    // Mux-OR: for each segment, OR all rows driving that segment
    reg [31:0] seg [0:`RFX_BUS_SEGS-1];

    integer r;
    integer s;
    always @(*) begin
        for (s = 0; s < `RFX_BUS_SEGS; s = s + 1)
            seg[s] = 32'd0;

        for (r = 0; r < NUM_ROWS; r = r + 1) begin
            if (vbus_drv_en[r]) begin
                if (vbus_seg_sel[2*r])
                    seg[1] = seg[1] | tile_to_vbus[32*r +: 32];
                else
                    seg[0] = seg[0] | tile_to_vbus[32*r +: 32];
            end
        end
    end

    assign vbus_data[31:0]  = seg[0];
    assign vbus_data[63:32] = seg[1];

endmodule
`default_nettype wire
