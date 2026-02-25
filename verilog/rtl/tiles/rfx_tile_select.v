// SPDX-License-Identifier: Apache-2.0
// RFX-1 SELECT Tile — 4-input mux with invert and wide mode
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_select (
    input  wire        clk,
    input  wire        rst_n,
    // Data
    input  wire [31:0] data_in0,
    input  wire [31:0] data_in1,
    input  wire [31:0] data_in2,
    input  wire [31:0] data_in3,
    input  wire [1:0]  cond,
    output reg  [31:0] result,
    // Config
    input  wire [1:0]  cfg_mode,
    input  wire        cfg_invert,
    input  wire        tile_en
);

    // Condition after optional invert
    wire [1:0] sel = cond ^ {2{cfg_invert}};

    // Combinational mux
    reg [31:0] mux_out;
    always @(*) begin
        mux_out = 32'd0;
        case (cfg_mode)
            `RFX_SEL_MUX2: begin
                mux_out = sel[0] ? data_in1 : data_in0;
            end
            `RFX_SEL_MUX4: begin
                case (sel)
                    2'd0: mux_out = data_in0;
                    2'd1: mux_out = data_in1;
                    2'd2: mux_out = data_in2;
                    2'd3: mux_out = data_in3;
                    default: mux_out = 32'd0;
                endcase
            end
            `RFX_SEL_WIDE: begin
                // Concatenate halves based on sel[0]
                mux_out = sel[0] ? {data_in1[15:0], data_in0[15:0]}
                                 : {data_in0[15:0], data_in1[15:0]};
            end
            default: begin
                mux_out = 32'd0;
            end
        endcase
    end

    // Registered output
    always @(posedge clk) begin
        if (!rst_n) begin
            result <= 32'd0;
        end else if (tile_en) begin
            result <= mux_out;
        end
    end

endmodule

`default_nettype wire
