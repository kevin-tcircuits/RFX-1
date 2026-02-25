// SPDX-License-Identifier: Apache-2.0
// RFX-1 Single Channel PWM Generator
`default_nettype none
`include "rfx_pkg.v"

module rfx_pwm_single (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] cfg_period,
    input  wire [15:0] cfg_duty,
    input  wire        cfg_enable,
    input  wire        cfg_polarity,
    output wire        pwm_out
);

    reg [15:0] counter;
    reg        pwm_raw;

    always @(posedge clk) begin
        if (!rst_n) begin
            counter <= 16'd0;
            pwm_raw <= 1'b0;
        end else if (!cfg_enable) begin
            counter <= 16'd0;
            pwm_raw <= 1'b0;
        end else begin
            if (counter >= cfg_period)
                counter <= 16'd0;
            else
                counter <= counter + 16'd1;

            pwm_raw <= (counter < cfg_duty);
        end
    end

    assign pwm_out = cfg_polarity ? ~pwm_raw : pwm_raw;

endmodule
`default_nettype wire
