// SPDX-License-Identifier: Apache-2.0
// RFX-1 Clock Control — fabric clock mux + 4 rate dividers
`default_nettype none
`include "rfx_pkg.v"

module rfx_clk_ctrl (
    input  wire        wb_clk_i,
    input  wire        user_clock2,
    input  wire        rst_n,
    input  wire        clk_sel,        // 0=wb_clk, 1=user_clock2
    input  wire [15:0] rate_div_0,     // rate divider for context 0
    input  wire [15:0] rate_div_1,     // rate divider for context 1
    input  wire [15:0] rate_div_2,     // rate divider for context 2
    input  wire [15:0] rate_div_3,     // rate divider for context 3
    input  wire [1:0]  ctx_id,         // current context
    output wire        fabric_clk,     // derived fabric clock
    output reg         fabric_tick     // tick pulse at divided rate
);

    // Clock mux (Yosys-friendly MUX, not glitch-free — acceptable for FPGA/ASIC
    // where both clocks are stable before selection)
    assign fabric_clk = clk_sel ? user_clock2 : wb_clk_i;

    // Rate divider counter
    reg [15:0] div_counter;

    // Select active rate divider based on context
    reg [15:0] active_rate_div;
    always @(*) begin
        case (ctx_id)
            2'd0: active_rate_div = rate_div_0;
            2'd1: active_rate_div = rate_div_1;
            2'd2: active_rate_div = rate_div_2;
            2'd3: active_rate_div = rate_div_3;
        endcase
    end

    // Rate divider logic — generates fabric_tick
    always @(posedge fabric_clk) begin
        if (!rst_n) begin
            div_counter <= 16'd0;
            fabric_tick <= 1'b0;
        end else begin
            fabric_tick <= 1'b0;
            if (active_rate_div == 16'd0) begin
                // Divide by 1: tick every cycle
                fabric_tick <= 1'b1;
                div_counter <= 16'd0;
            end else if (div_counter >= active_rate_div) begin
                fabric_tick <= 1'b1;
                div_counter <= 16'd0;
            end else begin
                div_counter <= div_counter + 16'd1;
            end
        end
    end

endmodule
`default_nettype wire
