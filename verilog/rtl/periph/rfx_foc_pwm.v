// SPDX-License-Identifier: Apache-2.0
// RFX-1 FOC PWM — Center-aligned complementary 3-phase PWM with dead-time
`default_nettype none
`include "rfx_pkg.v"

module rfx_foc_pwm (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [15:0] cfg_period,
    input  wire [15:0] cfg_duty_a,
    input  wire [15:0] cfg_duty_b,
    input  wire [15:0] cfg_duty_c,
    input  wire [9:0]  cfg_dead_time,
    input  wire        cfg_enable,
    input  wire        cfg_fault_clr,
    input  wire        fault_n,
    output reg         pwm_ah,
    output reg         pwm_al,
    output reg         pwm_bh,
    output reg         pwm_bl,
    output reg         pwm_ch,
    output reg         pwm_cl,
    output reg         adc_trigger
);

    // Center-aligned counter: counts up to cfg_period then down to 0
    reg [15:0] counter;
    reg        count_dir; // 0 = up, 1 = down

    // Fault latch
    reg fault_latched;

    always @(posedge clk) begin
        if (!rst_n) begin
            fault_latched <= 1'b0;
        end else if (cfg_fault_clr) begin
            fault_latched <= 1'b0;
        end else if (!fault_n) begin
            fault_latched <= 1'b1;
        end
    end

    wire fault_active = fault_latched || !fault_n;

    // Center-aligned counter
    always @(posedge clk) begin
        if (!rst_n) begin
            counter   <= 16'd0;
            count_dir <= 1'b0;
        end else if (!cfg_enable || fault_active) begin
            counter   <= 16'd0;
            count_dir <= 1'b0;
        end else begin
            if (!count_dir) begin
                // Counting up
                if (counter >= cfg_period) begin
                    count_dir <= 1'b1;
                    counter   <= counter - 16'd1;
                end else begin
                    counter <= counter + 16'd1;
                end
            end else begin
                // Counting down
                if (counter == 16'd0) begin
                    count_dir <= 1'b0;
                    counter   <= counter + 16'd1;
                end else begin
                    counter <= counter - 16'd1;
                end
            end
        end
    end

    // ADC trigger at peak (counter reaches cfg_period going up)
    always @(posedge clk) begin
        if (!rst_n)
            adc_trigger <= 1'b0;
        else
            adc_trigger <= cfg_enable && !fault_active &&
                           !count_dir && (counter == cfg_period);
    end

    // Raw compare outputs (before dead-time)
    wire cmp_a = (counter < cfg_duty_a);
    wire cmp_b = (counter < cfg_duty_b);
    wire cmp_c = (counter < cfg_duty_c);

    // Dead-time insertion using shift registers to delay edges
    // For each phase: high-side turns off immediately, low-side turns on after dead-time
    // Low-side turns off immediately, high-side turns on after dead-time

    reg [9:0] dt_cnt_a, dt_cnt_b, dt_cnt_c;
    reg       cmp_a_prev, cmp_b_prev, cmp_c_prev;
    reg       ah_raw, al_raw;
    reg       bh_raw, bl_raw;
    reg       ch_raw, cl_raw;

    // Phase A dead-time
    always @(posedge clk) begin
        if (!rst_n) begin
            dt_cnt_a  <= 10'd0;
            cmp_a_prev <= 1'b0;
            ah_raw    <= 1'b0;
            al_raw    <= 1'b0;
        end else if (!cfg_enable || fault_active) begin
            dt_cnt_a  <= 10'd0;
            cmp_a_prev <= 1'b0;
            ah_raw    <= 1'b0;
            al_raw    <= 1'b0;
        end else begin
            cmp_a_prev <= cmp_a;
            if (cmp_a && !cmp_a_prev) begin
                // Rising edge: high-side on after dead-time, low-side off immediately
                al_raw   <= 1'b0;
                dt_cnt_a <= cfg_dead_time;
            end else if (!cmp_a && cmp_a_prev) begin
                // Falling edge: high-side off immediately, low-side on after dead-time
                ah_raw   <= 1'b0;
                dt_cnt_a <= cfg_dead_time;
            end else if (dt_cnt_a != 10'd0) begin
                dt_cnt_a <= dt_cnt_a - 10'd1;
                if (dt_cnt_a == 10'd1) begin
                    // Dead-time expired: turn on the delayed side
                    if (cmp_a)
                        ah_raw <= 1'b1;
                    else
                        al_raw <= 1'b1;
                end
            end else begin
                // Steady state
                ah_raw <= cmp_a;
                al_raw <= ~cmp_a;
            end
        end
    end

    // Phase B dead-time
    always @(posedge clk) begin
        if (!rst_n) begin
            dt_cnt_b  <= 10'd0;
            cmp_b_prev <= 1'b0;
            bh_raw    <= 1'b0;
            bl_raw    <= 1'b0;
        end else if (!cfg_enable || fault_active) begin
            dt_cnt_b  <= 10'd0;
            cmp_b_prev <= 1'b0;
            bh_raw    <= 1'b0;
            bl_raw    <= 1'b0;
        end else begin
            cmp_b_prev <= cmp_b;
            if (cmp_b && !cmp_b_prev) begin
                bl_raw   <= 1'b0;
                dt_cnt_b <= cfg_dead_time;
            end else if (!cmp_b && cmp_b_prev) begin
                bh_raw   <= 1'b0;
                dt_cnt_b <= cfg_dead_time;
            end else if (dt_cnt_b != 10'd0) begin
                dt_cnt_b <= dt_cnt_b - 10'd1;
                if (dt_cnt_b == 10'd1) begin
                    if (cmp_b)
                        bh_raw <= 1'b1;
                    else
                        bl_raw <= 1'b1;
                end
            end else begin
                bh_raw <= cmp_b;
                bl_raw <= ~cmp_b;
            end
        end
    end

    // Phase C dead-time
    always @(posedge clk) begin
        if (!rst_n) begin
            dt_cnt_c  <= 10'd0;
            cmp_c_prev <= 1'b0;
            ch_raw    <= 1'b0;
            cl_raw    <= 1'b0;
        end else if (!cfg_enable || fault_active) begin
            dt_cnt_c  <= 10'd0;
            cmp_c_prev <= 1'b0;
            ch_raw    <= 1'b0;
            cl_raw    <= 1'b0;
        end else begin
            cmp_c_prev <= cmp_c;
            if (cmp_c && !cmp_c_prev) begin
                cl_raw   <= 1'b0;
                dt_cnt_c <= cfg_dead_time;
            end else if (!cmp_c && cmp_c_prev) begin
                ch_raw   <= 1'b0;
                dt_cnt_c <= cfg_dead_time;
            end else if (dt_cnt_c != 10'd0) begin
                dt_cnt_c <= dt_cnt_c - 10'd1;
                if (dt_cnt_c == 10'd1) begin
                    if (cmp_c)
                        ch_raw <= 1'b1;
                    else
                        cl_raw <= 1'b1;
                end
            end else begin
                ch_raw <= cmp_c;
                cl_raw <= ~cmp_c;
            end
        end
    end

    // Output registers with fault override
    always @(posedge clk) begin
        if (!rst_n || fault_active) begin
            pwm_ah <= 1'b0;
            pwm_al <= 1'b0;
            pwm_bh <= 1'b0;
            pwm_bl <= 1'b0;
            pwm_ch <= 1'b0;
            pwm_cl <= 1'b0;
        end else begin
            pwm_ah <= ah_raw;
            pwm_al <= al_raw;
            pwm_bh <= bh_raw;
            pwm_bl <= bl_raw;
            pwm_ch <= ch_raw;
            pwm_cl <= cl_raw;
        end
    end

endmodule
`default_nettype wire
