// SPDX-License-Identifier: Apache-2.0
// RFX-1 Quadrature Encoder Interface
`default_nettype none
`include "rfx_pkg.v"

module rfx_qei (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        qei_a,
    input  wire        qei_b,
    input  wire        qei_z,
    input  wire        cfg_enable,
    input  wire        cfg_z_reset,
    input  wire [15:0] cfg_vel_window,
    output reg  [31:0] position,
    output reg  [31:0] velocity
);

    // 2-stage synchronizers
    reg [1:0] a_sync, b_sync, z_sync;

    always @(posedge clk) begin
        if (!rst_n) begin
            a_sync <= 2'b00;
            b_sync <= 2'b00;
            z_sync <= 2'b00;
        end else begin
            a_sync <= {a_sync[0], qei_a};
            b_sync <= {b_sync[0], qei_b};
            z_sync <= {z_sync[0], qei_z};
        end
    end

    wire a_cur = a_sync[1];
    wire b_cur = b_sync[1];
    wire z_cur = z_sync[1];

    // Previous state for edge detection
    reg a_prev, b_prev, z_prev;

    always @(posedge clk) begin
        if (!rst_n) begin
            a_prev <= 1'b0;
            b_prev <= 1'b0;
            z_prev <= 1'b0;
        end else begin
            a_prev <= a_cur;
            b_prev <= b_cur;
            z_prev <= z_cur;
        end
    end

    // Quadrature decode — standard state machine
    // State = {A, B}, transitions determine direction
    wire [1:0] prev_state = {a_prev, b_prev};
    wire [1:0] cur_state  = {a_cur, b_cur};
    wire state_changed = (prev_state != cur_state);

    // Direction decode: forward when A leads B, reverse when B leads A
    reg count_up;
    reg count_valid;

    always @(*) begin
        count_up    = 1'b0;
        count_valid = 1'b0;
        if (state_changed) begin
            count_valid = 1'b1;
            case (prev_state)
                2'b00: count_up = (cur_state == 2'b01); // 00->01 = fwd (A leads)
                2'b01: count_up = (cur_state == 2'b11);
                2'b11: count_up = (cur_state == 2'b10);
                2'b10: count_up = (cur_state == 2'b00);
                default: count_valid = 1'b0;
            endcase
        end
    end

    // Index pulse rising edge
    wire z_rising = z_cur && !z_prev;

    // Position counter
    always @(posedge clk) begin
        if (!rst_n) begin
            position <= 32'd0;
        end else if (!cfg_enable) begin
            position <= 32'd0;
        end else begin
            if (cfg_z_reset && z_rising)
                position <= 32'd0;
            else if (count_valid)
                position <= count_up ? (position + 32'd1) : (position - 32'd1);
        end
    end

    // Velocity estimation: count position changes over cfg_vel_window clocks
    reg [15:0] vel_timer;
    reg [31:0] vel_accum;

    always @(posedge clk) begin
        if (!rst_n) begin
            vel_timer <= 16'd0;
            vel_accum <= 32'd0;
            velocity  <= 32'd0;
        end else if (!cfg_enable) begin
            vel_timer <= 16'd0;
            vel_accum <= 32'd0;
            velocity  <= 32'd0;
        end else begin
            if (vel_timer >= cfg_vel_window) begin
                velocity  <= vel_accum;
                vel_accum <= 32'd0;
                vel_timer <= 16'd0;
            end else begin
                vel_timer <= vel_timer + 16'd1;
                if (count_valid) begin
                    if (count_up)
                        vel_accum <= vel_accum + 32'd1;
                    else
                        vel_accum <= vel_accum - 32'd1;
                end
            end
        end
    end

endmodule
`default_nettype wire
