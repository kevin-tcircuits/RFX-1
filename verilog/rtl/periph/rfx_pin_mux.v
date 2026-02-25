// SPDX-License-Identifier: Apache-2.0
// RFX-1 Pin Multiplexer — 38 GPIO pins, 4-bit function select (simplified for 8x5)
`default_nettype none
`include "rfx_pkg.v"

module rfx_pin_mux (
    input  wire        clk,
    input  wire        rst_n,
    // Pad interface
    input  wire [37:0] gpio_in,
    output reg  [37:0] gpio_out,
    output reg  [37:0] gpio_oeb,
    // Pin function config: 4 bits per pin, 38 pins = 152 bits
    input  wire [151:0] cfg_pin_func,
    // FOC PWM outputs (1 instance x 6 signals)
    input  wire [5:0]  foc_pwm_0,     // {ch, cl, bh, bl, ah, al}
    // QEI inputs (1 instance x 3 signals)
    output wire [2:0]  qei_0,         // {z, b, a}
    // Single PWM outputs (3)
    input  wire [2:0]  pwm_single,
    // CAN
    input  wire        can_tx_o,
    output wire        can_rx_i,
    // SPI (1 instance x 4 signals)
    input  wire        spi0_sclk,
    input  wire        spi0_mosi,
    output wire        spi0_miso,
    input  wire        spi0_cs_n,
    // Fabric I/O
    input  wire [31:0] fabric_out,
    output wire [31:0] fabric_in
);

    // ========================================================
    // Pin assignment map (default):
    //  Pins  0-5:   FOC_PWM_0 (ah,al,bh,bl,ch,cl)
    //  Pins 18-20:  QEI_0 (a,b,z)
    //  Pin  27:     CAN_TX
    //  Pin  28:     CAN_RX
    //  Pins 29-32:  SPI0 (sclk,mosi,miso,cs_n)
    //  Pins 33-35:  Single PWM or GPIO
    //  Fabric I/O uses remaining pins via function select
    // ========================================================

    // Extract 4-bit function select per pin
    wire [3:0] pin_func [0:37];
    genvar p;
    generate
        for (p = 0; p < 38; p = p + 1) begin : gen_func_extract
            assign pin_func[p] = cfg_pin_func[p*4 +: 4];
        end
    endgenerate

    // QEI input routing (directly from pins when func matches)
    reg [2:0] qei_0_r;
    assign qei_0 = qei_0_r;

    // CAN RX input
    reg can_rx_r;
    assign can_rx_i = can_rx_r;

    // SPI MISO input
    reg spi0_miso_r;
    assign spi0_miso = spi0_miso_r;

    // Fabric input capture
    reg [31:0] fabric_in_r;
    assign fabric_in = fabric_in_r;

    // Per-pin mux logic
    integer i;
    always @(posedge clk) begin
        if (!rst_n) begin
            gpio_out    <= 38'd0;
            gpio_oeb    <= {38{1'b1}}; // all high-Z
            qei_0_r     <= 3'd0;
            can_rx_r    <= 1'b1;
            spi0_miso_r <= 1'b1;
            fabric_in_r <= 32'd0;
        end else begin
            // Default: all pins high-Z, outputs 0
            gpio_out <= 38'd0;
            gpio_oeb <= {38{1'b1}};

            for (i = 0; i < 38; i = i + 1) begin
                case (pin_func[i])
                    `RFX_PIN_GPIO: begin
                        // GPIO mode: directly controlled by fabric
                        gpio_oeb[i] <= 1'b1; // input by default in GPIO mode
                    end

                    `RFX_PIN_FOC_PWM: begin
                        // FOC PWM output (only instance 0)
                        gpio_oeb[i] <= 1'b0; // output
                        if (i < 6)
                            gpio_out[i] <= foc_pwm_0[i];
                    end

                    `RFX_PIN_QEI: begin
                        // QEI input (only instance 0)
                        gpio_oeb[i] <= 1'b1; // input
                        if (i >= 18 && i <= 20)
                            qei_0_r[i - 18] <= gpio_in[i];
                    end

                    `RFX_PIN_PWM: begin
                        // Single PWM output
                        gpio_oeb[i] <= 1'b0;
                        if (i >= 33 && i <= 35)
                            gpio_out[i] <= pwm_single[i - 33];
                        else if (i < 3)
                            gpio_out[i] <= pwm_single[i];
                    end

                    `RFX_PIN_CAN: begin
                        if (i == 27) begin
                            gpio_oeb[i] <= 1'b0; // TX output
                            gpio_out[i] <= can_tx_o;
                        end else if (i == 28) begin
                            gpio_oeb[i] <= 1'b1; // RX input
                            can_rx_r    <= gpio_in[i];
                        end
                    end

                    `RFX_PIN_SPI: begin
                        if (i == 29) begin
                            // SCLK output
                            gpio_oeb[i] <= 1'b0;
                            gpio_out[i] <= spi0_sclk;
                        end else if (i == 30) begin
                            // MOSI output
                            gpio_oeb[i] <= 1'b0;
                            gpio_out[i] <= spi0_mosi;
                        end else if (i == 31) begin
                            // MISO input
                            gpio_oeb[i] <= 1'b1;
                            spi0_miso_r <= gpio_in[i];
                        end else if (i == 32) begin
                            // CS_N output
                            gpio_oeb[i] <= 1'b0;
                            gpio_out[i] <= spi0_cs_n;
                        end
                    end

                    `RFX_PIN_FABRIC_IO: begin
                        // Fabric I/O: bidirectional
                        if (i < 32) begin
                            gpio_oeb[i] <= 1'b0; // output from fabric
                            gpio_out[i] <= fabric_out[i];
                            fabric_in_r[i] <= gpio_in[i];
                        end
                    end

                    default: begin
                        gpio_oeb[i] <= 1'b1; // high-Z
                    end
                endcase
            end
        end
    end

endmodule
`default_nettype wire
