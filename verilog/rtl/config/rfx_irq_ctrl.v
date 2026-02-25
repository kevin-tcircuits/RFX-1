// SPDX-License-Identifier: Apache-2.0
// RFX-1 IRQ Controller — aggregates sources, W1C flags, maps to 3x user_irq
`default_nettype none
`include "rfx_pkg.v"

module rfx_irq_ctrl (
    input  wire        clk,
    input  wire        rst_n,

    // IRQ sources (active-high pulses or level)
    input  wire        irq_exec_done,
    input  wire        irq_fault,
    input  wire        irq_can_rx,
    input  wire        irq_watchdog,

    // IRQ enable mask (from WB)
    input  wire [31:0] irq_en,

    // W1C interface (from WB slave — pulse)
    input  wire [31:0] irq_flags_clr,

    // Status output (read by WB)
    output reg  [31:0] irq_flags,

    // Caravel IRQ outputs (active high)
    output wire [2:0]  user_irq
);

    // Edge detection registers
    reg irq_exec_done_d, irq_fault_d, irq_can_rx_d, irq_watchdog_d;

    wire irq_exec_done_rising = irq_exec_done & ~irq_exec_done_d;
    wire irq_fault_rising     = irq_fault     & ~irq_fault_d;
    wire irq_can_rx_rising    = irq_can_rx    & ~irq_can_rx_d;
    wire irq_watchdog_rising  = irq_watchdog  & ~irq_watchdog_d;

    // Edge detect pipeline
    always @(posedge clk) begin
        if (!rst_n) begin
            irq_exec_done_d <= 1'b0;
            irq_fault_d     <= 1'b0;
            irq_can_rx_d    <= 1'b0;
            irq_watchdog_d  <= 1'b0;
        end else begin
            irq_exec_done_d <= irq_exec_done;
            irq_fault_d     <= irq_fault;
            irq_can_rx_d    <= irq_can_rx;
            irq_watchdog_d  <= irq_watchdog;
        end
    end

    // IRQ flags register: set on rising edge of source, clear on W1C
    wire [31:0] irq_set = {28'd0,
        irq_watchdog_rising,
        irq_can_rx_rising,
        irq_fault_rising,
        irq_exec_done_rising
    };

    always @(posedge clk) begin
        if (!rst_n) begin
            irq_flags <= 32'd0;
        end else begin
            irq_flags <= (irq_flags | irq_set) & ~irq_flags_clr;
        end
    end

    // Map to 3x user_irq
    // user_irq[0] = exec_done OR fault (masked by irq_en)
    // user_irq[1] = CAN RX (masked)
    // user_irq[2] = watchdog (masked)
    assign user_irq[0] = |(irq_flags[1:0] & irq_en[1:0]);
    assign user_irq[1] = irq_flags[2] & irq_en[2];
    assign user_irq[2] = irq_flags[3] & irq_en[3];

endmodule
`default_nettype wire
