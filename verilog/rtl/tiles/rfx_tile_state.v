// SPDX-License-Identifier: Apache-2.0
// RFX-1 STATE Tile — 4x32-bit register bank with counter and context save/restore
`default_nettype none
`include "rfx_pkg.v"

module rfx_tile_state (
    input  wire        clk,
    input  wire        rst_n,
    // Data
    input  wire [31:0] data_in,
    input  wire        write_en,
    output wire [31:0] data_out,       // combinational read
    // Config
    input  wire [1:0]  cfg_mode,
    input  wire [1:0]  cfg_reg_sel,
    input  wire [7:0]  cfg_inc_val,    // signed increment for counter mode
    input  wire        tile_en,
    // Context save/restore
    input  wire        ctx_save,
    input  wire        ctx_restore,
    output reg  [31:0] ctx_save_data,
    input  wire [31:0] ctx_restore_data
);

    // 4x32-bit register bank
    reg [31:0] regs [0:3];

    // Context sequencing counter
    reg [1:0] ctx_cnt;
    reg       ctx_saving;
    reg       ctx_restoring;

    // Combinational read
    assign data_out = regs[cfg_reg_sel];

    // Sign-extend the 8-bit increment
    wire signed [31:0] inc_val = {{24{cfg_inc_val[7]}}, cfg_inc_val};

    always @(posedge clk) begin
        if (!rst_n) begin
            regs[0]       <= 32'd0;
            regs[1]       <= 32'd0;
            regs[2]       <= 32'd0;
            regs[3]       <= 32'd0;
            ctx_cnt       <= 2'd0;
            ctx_saving    <= 1'b0;
            ctx_restoring <= 1'b0;
            ctx_save_data <= 32'd0;
        end else begin
            // Context save sequencing
            if (ctx_save && !ctx_saving && !ctx_restoring) begin
                ctx_saving    <= 1'b1;
                ctx_cnt       <= 2'd0;
                ctx_save_data <= regs[0];
            end else if (ctx_saving) begin
                if (ctx_cnt == 2'd3) begin
                    ctx_saving <= 1'b0;
                    ctx_cnt    <= 2'd0;
                end else begin
                    ctx_cnt       <= ctx_cnt + 2'd1;
                    ctx_save_data <= regs[ctx_cnt + 2'd1];
                end
            end

            // Context restore sequencing
            if (ctx_restore && !ctx_restoring && !ctx_saving) begin
                ctx_restoring <= 1'b1;
                ctx_cnt       <= 2'd0;
            end else if (ctx_restoring) begin
                regs[ctx_cnt] <= ctx_restore_data;
                if (ctx_cnt == 2'd3) begin
                    ctx_restoring <= 1'b0;
                    ctx_cnt       <= 2'd0;
                end else begin
                    ctx_cnt <= ctx_cnt + 2'd1;
                end
            end

            // Normal operation (only when not saving/restoring)
            if (!ctx_saving && !ctx_restoring && tile_en) begin
                case (cfg_mode)
                    `RFX_STATE_VARIABLE: begin
                        if (write_en)
                            regs[cfg_reg_sel] <= data_in;
                    end
                    `RFX_STATE_COUNTER: begin
                        regs[cfg_reg_sel] <= regs[cfg_reg_sel] + inc_val;
                    end
                    `RFX_STATE_HOLD: begin
                        // Read-only, no writes
                    end
                    default: ;
                endcase
            end
        end
    end

endmodule

`default_nettype wire
