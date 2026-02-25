// SPDX-License-Identifier: Apache-2.0
// RFX-1 8:1 Routing Mux
// Selects one of 8 sources (N/S/E/W/Hbus/Vbus/Local/Zero).
// Optional registered output controlled by reg_en.

`default_nettype none
`include "rfx_pkg.v"

module rfx_routing_mux8 (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] in_north,
    input  wire [31:0] in_south,
    input  wire [31:0] in_east,
    input  wire [31:0] in_west,
    input  wire [31:0] in_hbus,
    input  wire [31:0] in_vbus,
    input  wire [31:0] in_local,
    // in_zero is implicit (32'd0)
    input  wire [2:0]  sel,
    input  wire        reg_en,    // 1=registered output, 0=combinational
    output wire [31:0] out
);

    // ------------------------------------------------------------
    // Combinational 8:1 mux
    // ------------------------------------------------------------
    reg [31:0] mux_out;

    always @(*) begin
        case (sel)
            `RFX_MUX_NORTH: mux_out = in_north;
            `RFX_MUX_SOUTH: mux_out = in_south;
            `RFX_MUX_EAST:  mux_out = in_east;
            `RFX_MUX_WEST:  mux_out = in_west;
            `RFX_MUX_HBUS:  mux_out = in_hbus;
            `RFX_MUX_VBUS:  mux_out = in_vbus;
            `RFX_MUX_LOCAL: mux_out = in_local;
            `RFX_MUX_ZERO:  mux_out = 32'd0;
            default:         mux_out = 32'd0;
        endcase
    end

    // ------------------------------------------------------------
    // Optional output register
    // ------------------------------------------------------------
    reg [31:0] mux_out_r;

    always @(posedge clk) begin
        if (!rst_n)
            mux_out_r <= 32'd0;
        else
            mux_out_r <= mux_out;
    end

    assign out = reg_en ? mux_out_r : mux_out;

endmodule

`default_nettype wire
