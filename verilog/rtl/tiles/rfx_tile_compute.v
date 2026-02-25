// SPDX-License-Identifier: Apache-2.0
// RFX-1 COMPUTE Tile — 32-bit ALU with saturation and flags
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_compute (
    input  wire        clk,
    input  wire        rst_n,
    // Data
    input  wire [31:0] data_a,
    input  wire [31:0] data_b,
    output reg  [31:0] result,
    output reg  [3:0]  cmp_flags,   // {overflow, negative, zero, carry}
    // Config
    input  wire [3:0]  cfg_opcode,
    input  wire [2:0]  cfg_cmp_mode,
    input  wire [4:0]  cfg_shift_amt,
    input  wire        cfg_sat_en,
    input  wire        cfg_abs_out,
    input  wire        tile_en
);

    // Internal combinational signals
    reg  [31:0] alu_result;
    reg  [3:0]  alu_flags;  // {overflow, negative, zero, carry}

    // Adder / subtractor intermediates
    wire [32:0] sum_ext  = {1'b0, data_a} + {1'b0, data_b};
    wire [32:0] diff_ext = {1'b0, data_a} - {1'b0, data_b};

    // Signed overflow detection
    wire add_overflow = (data_a[31] == data_b[31]) && (sum_ext[31] != data_a[31]);
    wire sub_overflow = (data_a[31] != data_b[31]) && (diff_ext[31] != data_a[31]);

    // Comparison helpers (signed)
    wire signed [31:0] sa = data_a;
    wire signed [31:0] sb = data_b;

    // CMP result based on mode
    reg cmp_result;
    always @(*) begin
        case (cfg_cmp_mode)
            `RFX_CMP_EQ: cmp_result = (data_a == data_b);
            `RFX_CMP_NE: cmp_result = (data_a != data_b);
            `RFX_CMP_LT: cmp_result = (sa < sb);
            `RFX_CMP_LE: cmp_result = (sa <= sb);
            `RFX_CMP_GT: cmp_result = (sa > sb);
            `RFX_CMP_GE: cmp_result = (sa >= sb);
            default:      cmp_result = 1'b0;
        endcase
    end

    // Shift carry-out helpers
    wire shl_carry = (cfg_shift_amt == 5'd0) ? 1'b0 : data_a[32 - cfg_shift_amt];
    wire shr_carry = (cfg_shift_amt == 5'd0) ? 1'b0 : data_a[cfg_shift_amt - 1];

    // Main ALU
    always @(*) begin
        alu_result = 32'd0;
        alu_flags  = 4'd0;

        case (cfg_opcode)
            `RFX_OP_ADD: begin
                alu_result = sum_ext[31:0];
                alu_flags[`RFX_FLAG_CARRY]    = sum_ext[32];
                alu_flags[`RFX_FLAG_OVERFLOW] = add_overflow;
                alu_flags[`RFX_FLAG_ZERO]     = (sum_ext[31:0] == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = sum_ext[31];
            end

            `RFX_OP_SUB: begin
                alu_result = diff_ext[31:0];
                alu_flags[`RFX_FLAG_CARRY]    = diff_ext[32];  // borrow
                alu_flags[`RFX_FLAG_OVERFLOW] = sub_overflow;
                alu_flags[`RFX_FLAG_ZERO]     = (diff_ext[31:0] == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = diff_ext[31];
            end

            `RFX_OP_CMP: begin
                alu_result = {31'd0, cmp_result};
                // Flags from subtraction
                alu_flags[`RFX_FLAG_CARRY]    = diff_ext[32];
                alu_flags[`RFX_FLAG_OVERFLOW] = sub_overflow;
                alu_flags[`RFX_FLAG_ZERO]     = (diff_ext[31:0] == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = diff_ext[31];
            end

            `RFX_OP_AND: begin
                alu_result = data_a & data_b;
                alu_flags[`RFX_FLAG_ZERO] = ((data_a & data_b) == 32'd0);
            end

            `RFX_OP_OR: begin
                alu_result = data_a | data_b;
                alu_flags[`RFX_FLAG_ZERO] = ((data_a | data_b) == 32'd0);
            end

            `RFX_OP_XOR: begin
                alu_result = data_a ^ data_b;
                alu_flags[`RFX_FLAG_ZERO] = ((data_a ^ data_b) == 32'd0);
            end

            `RFX_OP_SHL: begin
                alu_result = data_a << cfg_shift_amt;
                alu_flags[`RFX_FLAG_CARRY] = shl_carry;
                alu_flags[`RFX_FLAG_ZERO]  = ((data_a << cfg_shift_amt) == 32'd0);
            end

            `RFX_OP_SHR: begin
                alu_result = data_a >> cfg_shift_amt;
                alu_flags[`RFX_FLAG_CARRY] = shr_carry;
                alu_flags[`RFX_FLAG_ZERO]  = ((data_a >> cfg_shift_amt) == 32'd0);
            end

            `RFX_OP_SAR: begin
                alu_result = $signed(data_a) >>> cfg_shift_amt;
                alu_flags[`RFX_FLAG_CARRY] = shr_carry;
                alu_flags[`RFX_FLAG_ZERO]  = (($signed(data_a) >>> cfg_shift_amt) == 32'd0);
            end

            `RFX_OP_NEG: begin
                alu_result = -data_a;
                alu_flags[`RFX_FLAG_ZERO]     = (data_a == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = (~data_a + 1'b1) >> 31;
                alu_flags[`RFX_FLAG_OVERFLOW] = (data_a == 32'h80000000);
            end

            `RFX_OP_ABS: begin
                alu_result = data_a[31] ? (-data_a) : data_a;
                alu_flags[`RFX_FLAG_ZERO] = (data_a == 32'd0);
            end

            `RFX_OP_MIN: begin
                alu_result = (sa < sb) ? data_a : data_b;
                alu_flags[`RFX_FLAG_ZERO]     = (alu_result == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = alu_result[31];
            end

            `RFX_OP_MAX: begin
                alu_result = (sa > sb) ? data_a : data_b;
                alu_flags[`RFX_FLAG_ZERO]     = (alu_result == 32'd0);
                alu_flags[`RFX_FLAG_NEGATIVE] = alu_result[31];
            end

            `RFX_OP_PASS_A: begin
                alu_result = data_a;
            end

            `RFX_OP_PASS_B: begin
                alu_result = data_b;
            end

            `RFX_OP_NOP: begin
                alu_result = 32'd0;
            end

            default: begin
                alu_result = 32'd0;
            end
        endcase
    end

    // Saturation logic (ADD/SUB only)
    reg [31:0] sat_result;
    always @(*) begin
        sat_result = alu_result;
        if (cfg_sat_en) begin
            case (cfg_opcode)
                `RFX_OP_ADD: begin
                    if (add_overflow)
                        sat_result = data_a[31] ? 32'h80000000 : 32'h7FFFFFFF;
                end
                `RFX_OP_SUB: begin
                    if (sub_overflow)
                        sat_result = data_a[31] ? 32'h80000000 : 32'h7FFFFFFF;
                end
                default: ;
            endcase
        end
    end

    // Absolute-value post-processing
    wire [31:0] final_result = cfg_abs_out ? (sat_result[31] ? (-sat_result) : sat_result)
                                           : sat_result;

    // Registered output
    always @(posedge clk) begin
        if (!rst_n) begin
            result    <= 32'd0;
            cmp_flags <= 4'd0;
        end else if (tile_en) begin
            result    <= final_result;
            cmp_flags <= alu_flags;
        end
    end

endmodule

`default_nettype wire
