// SPDX-License-Identifier: Apache-2.0
// RFX-1 Shared Lookup Table — 64x16-bit with TRIG quadrant folding
`default_nettype none
`include "rfx_pkg.v"

module rfx_shared_lut (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        cfg_mode,       // 0=RAW, 1=TRIG
    input  wire [5:0]  addr,
    output reg  [15:0] data_out,
    output reg  [15:0] data_out_adj,
    input  wire        wr_en,
    input  wire [5:0]  wr_addr,
    input  wire [15:0] wr_data
);

    // 64-entry x 16-bit register file
    reg [15:0] lut [0:63];

    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            for (i = 0; i < 64; i = i + 1)
                lut[i] <= 16'd0;
        end else if (wr_en) begin
            lut[wr_addr] <= wr_data;
        end
    end

    // Quadrant folding for TRIG mode
    // addr[5:4] = quadrant, addr[3:0] = position within quadrant
    wire [1:0] quadrant     = addr[5:4];
    wire [3:0] quad_pos     = addr[3:0];

    // Folded address for sin lookup
    wire [3:0] sin_fold_idx = (quadrant[0]) ? (4'd15 - quad_pos) : quad_pos;
    wire       sin_negate   = quadrant[1]; // Q2, Q3 are negative

    // Cos = sin(addr + 16): shift by one quadrant
    wire [5:0] cos_addr     = addr + 6'd16;
    wire [1:0] cos_quadrant = cos_addr[5:4];
    wire [3:0] cos_quad_pos = cos_addr[3:0];
    wire [3:0] cos_fold_idx = (cos_quadrant[0]) ? (4'd15 - cos_quad_pos) : cos_quad_pos;
    wire       cos_negate   = cos_quadrant[1];

    // RAW mode adjacent address
    wire [5:0] raw_adj_addr = addr + 6'd1;

    // Registered output
    always @(posedge clk) begin
        if (!rst_n) begin
            data_out     <= 16'd0;
            data_out_adj <= 16'd0;
        end else begin
            if (cfg_mode == `RFX_LUT_RAW) begin
                // RAW mode: direct lookup with adjacent entry
                data_out     <= lut[addr];
                data_out_adj <= lut[raw_adj_addr];
            end else begin
                // TRIG mode: quadrant-folded sin/cos
                data_out     <= sin_negate ? (~lut[{2'b00, sin_fold_idx}] + 16'd1)
                                           : lut[{2'b00, sin_fold_idx}];
                data_out_adj <= cos_negate ? (~lut[{2'b00, cos_fold_idx}] + 16'd1)
                                           : lut[{2'b00, cos_fold_idx}];
            end
        end
    end

endmodule
`default_nettype wire
