// SPDX-License-Identifier: Apache-2.0
// RFX-1 I/O Clamp — Input filtering + output clamping
`default_nettype none
`include "rfx_pkg.v"

module rfx_io_clamp (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        cfg_enable,
    input  wire        fault_active,
    // Raw pad interface
    input  wire [37:0] io_in,
    input  wire [37:0] io_out,
    input  wire [37:0] io_oeb,
    // Clamped interface
    output reg  [37:0] clamped_in,
    output reg  [37:0] clamped_out,
    output reg  [37:0] clamped_oeb,
    // Config per pin
    input  wire [37:0] cfg_input_filter_en,
    input  wire [37:0] cfg_output_safe
);

    // ========================================================
    // Input filtering: 3-stage synchronizer + majority-of-5 filter
    // ========================================================
    reg [37:0] sync_s1, sync_s2, sync_s3;
    reg [37:0] filter_s4, filter_s5;

    // 3-stage synchronizer
    always @(posedge clk) begin
        if (!rst_n) begin
            sync_s1  <= 38'd0;
            sync_s2  <= 38'd0;
            sync_s3  <= 38'd0;
            filter_s4 <= 38'd0;
            filter_s5 <= 38'd0;
        end else begin
            sync_s1  <= io_in;
            sync_s2  <= sync_s1;
            sync_s3  <= sync_s2;
            filter_s4 <= sync_s3;
            filter_s5 <= filter_s4;
        end
    end

    // Majority-of-5 filter: output is 1 if 3 or more of 5 samples are 1
    // majority(a,b,c,d,e) = (a&b)|(a&c)|(a&d)|(a&e)|(b&c)|(b&d)|(b&e)|(c&d)|(c&e)|(d&e)
    // Simplified: if sum >= 3, output 1
    wire [37:0] maj_result;

    genvar g;
    generate
        for (g = 0; g < 38; g = g + 1) begin : gen_majority
            wire [2:0] sum = {2'b00, sync_s1[g]} + {2'b00, sync_s2[g]} +
                             {2'b00, sync_s3[g]} + {2'b00, filter_s4[g]} +
                             {2'b00, filter_s5[g]};
            assign maj_result[g] = (sum >= 3'd3);
        end
    endgenerate

    // Select filtered or raw input per pin
    always @(posedge clk) begin
        if (!rst_n) begin
            clamped_in <= 38'd0;
        end else begin
            clamped_in <= (cfg_input_filter_en & maj_result) |
                          (~cfg_input_filter_en & sync_s3);
        end
    end

    // ========================================================
    // Output clamping
    // When disabled or fault: drive outputs to safe state, disable OE
    // ========================================================
    always @(posedge clk) begin
        if (!rst_n) begin
            clamped_out <= 38'd0;
            clamped_oeb <= {38{1'b1}}; // all outputs disabled
        end else if (!cfg_enable || fault_active) begin
            clamped_out <= cfg_output_safe;
            clamped_oeb <= {38{1'b1}}; // disable all outputs
        end else begin
            clamped_out <= io_out;
            clamped_oeb <= io_oeb;
        end
    end

endmodule
`default_nettype wire
