// SPDX-License-Identifier: Apache-2.0
// RFX-1 MULTIPLY Tile — 16x16 signed multiply with MAC and Q16.16 support
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_multiply (
    input  wire        clk,
    input  wire        rst_n,
    // Data
    input  wire [31:0] data_a,
    input  wire [31:0] data_b,
    output reg  [31:0] result,
    // Config
    input  wire [1:0]  cfg_mode,
    input  wire [15:0] cfg_const,
    input  wire        cfg_q16_shift,
    input  wire        cfg_acc_clear,
    input  wire        tile_en
);

    // Internal accumulator for MAC
    reg signed [31:0] accumulator;

    // Multiplication operands (16-bit signed)
    wire signed [15:0] op_a = data_a[15:0];
    wire signed [15:0] op_b = data_b[15:0];
    wire signed [15:0] op_c = cfg_const;

    // 16x16 → 32 signed products
    wire signed [31:0] prod_ab = op_a * op_b;
    wire signed [31:0] prod_ac = op_a * op_c;

    // Q16.16 shift (arithmetic right shift by 16)
    wire signed [31:0] prod_ab_shifted = prod_ab >>> 16;
    wire signed [31:0] prod_ac_shifted = prod_ac >>> 16;

    // Select product with optional Q16 shift
    wire signed [31:0] mul_result   = cfg_q16_shift ? prod_ab_shifted : prod_ab;
    wire signed [31:0] scale_result = cfg_q16_shift ? prod_ac_shifted : prod_ac;

    // MAC accumulation
    wire signed [31:0] mac_sum = accumulator + (cfg_q16_shift ? prod_ab_shifted : prod_ab);

    // Registered output
    always @(posedge clk) begin
        if (!rst_n) begin
            result      <= 32'd0;
            accumulator <= 32'd0;
        end else begin
            if (cfg_acc_clear) begin
                accumulator <= 32'd0;
            end

            if (tile_en) begin
                case (cfg_mode)
                    `RFX_MUL_MUL: begin
                        result <= mul_result;
                    end
                    `RFX_MUL_SCALE: begin
                        result <= scale_result;
                    end
                    `RFX_MUL_MAC: begin
                        if (cfg_acc_clear) begin
                            accumulator <= cfg_q16_shift ? prod_ab_shifted : prod_ab;
                            result      <= cfg_q16_shift ? prod_ab_shifted : prod_ab;
                        end else begin
                            accumulator <= mac_sum;
                            result      <= mac_sum;
                        end
                    end
                    default: begin
                        result <= 32'd0;
                    end
                endcase
            end
        end
    end

endmodule

`default_nettype wire
