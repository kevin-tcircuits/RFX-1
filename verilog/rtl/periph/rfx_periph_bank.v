// SPDX-License-Identifier: Apache-2.0
// RFX-1 Peripheral Bank — Instantiates all peripherals (simplified for 8x5 grid)
`default_nettype none
`include "rfx_pkg.v"

module rfx_periph_bank (
    input  wire        clk,
    input  wire        rst_n,
    // Peripheral config from WB
    input  wire        periph_wr_en,
    input  wire [7:0]  periph_addr,
    input  wire [31:0] periph_wr_data,
    output reg  [31:0] periph_rd_data,
    // GPIO pads
    input  wire [37:0] io_in,
    output wire [37:0] io_out,
    output wire [37:0] io_oeb,
    // Fabric interface (flattened: 16 x 32-bit = 512 bits)
    input  wire [511:0] fabric_to_periph,
    output wire [511:0] periph_to_fabric,
    // IRQ outputs
    output wire        irq_can_rx,
    output wire        irq_fault
);

    // ========================================================
    // Peripheral configuration registers (addressed by periph_addr)
    // ========================================================
    // FOC PWM 0 config
    reg [15:0] foc_period;
    reg [15:0] foc_duty_a;
    reg [15:0] foc_duty_b;
    reg [15:0] foc_duty_c;
    reg [9:0]  foc_dead_time;
    reg        foc_enable;
    reg        foc_fault_clr;

    // QEI 0 config
    reg        qei_enable;
    reg        qei_z_reset;
    reg [15:0] qei_vel_window;

    // Single PWM 0-2 config
    reg [15:0] pwm_period   [0:2];
    reg [15:0] pwm_duty     [0:2];
    reg        pwm_enable   [0:2];
    reg        pwm_polarity [0:2];

    // CAN config
    reg [15:0] can_baud_div;
    reg        can_enable;
    reg [28:0] can_acc_id;
    reg [28:0] can_acc_mask;

    // SPI 0 config
    reg [7:0]  spi_clk_div;
    reg        spi_cpol;
    reg        spi_cpha;
    reg        spi_word_size;
    reg        spi_enable;

    // LUT 0 config
    reg        lut_mode;

    // Pin mux config
    reg [151:0] pin_func_cfg;

    // I/O clamp config
    reg        ioclamp_enable;
    reg [37:0] ioclamp_filter_en;
    reg [37:0] ioclamp_output_safe;

    // ========================================================
    // Config register write decode
    // ========================================================
    integer ci;
    always @(posedge clk) begin
        if (!rst_n) begin
            foc_period    <= 16'd0;
            foc_duty_a    <= 16'd0;
            foc_duty_b    <= 16'd0;
            foc_duty_c    <= 16'd0;
            foc_dead_time <= 10'd0;
            foc_enable    <= 1'b0;
            foc_fault_clr <= 1'b0;
            qei_enable    <= 1'b0;
            qei_z_reset   <= 1'b0;
            qei_vel_window<= 16'd0;
            for (ci = 0; ci < 3; ci = ci + 1) begin
                pwm_period[ci]   <= 16'd0;
                pwm_duty[ci]     <= 16'd0;
                pwm_enable[ci]   <= 1'b0;
                pwm_polarity[ci] <= 1'b0;
            end
            can_baud_div      <= 16'd0;
            can_enable        <= 1'b0;
            can_acc_id        <= 29'd0;
            can_acc_mask      <= 29'd0;
            spi_clk_div       <= 8'd0;
            spi_cpol          <= 1'b0;
            spi_cpha          <= 1'b0;
            spi_word_size     <= 1'b0;
            spi_enable        <= 1'b0;
            lut_mode          <= 1'b0;
            pin_func_cfg      <= 152'd0;
            ioclamp_enable    <= 1'b0;
            ioclamp_filter_en <= 38'd0;
            ioclamp_output_safe <= 38'd0;
        end else if (periph_wr_en) begin
            case (periph_addr)
                // FOC PWM 0: addr 0x00-0x05
                8'h00: foc_period    <= periph_wr_data[15:0];
                8'h01: foc_duty_a    <= periph_wr_data[15:0];
                8'h02: foc_duty_b    <= periph_wr_data[15:0];
                8'h03: foc_duty_c    <= periph_wr_data[15:0];
                8'h04: foc_dead_time <= periph_wr_data[9:0];
                8'h05: {foc_fault_clr, foc_enable} <= periph_wr_data[1:0];
                // QEI 0: addr 0x18-0x19
                8'h18: {qei_z_reset, qei_enable} <= periph_wr_data[1:0];
                8'h19: qei_vel_window <= periph_wr_data[15:0];
                // Single PWM 0-2: addr 0x20-0x25
                8'h20: pwm_period[0]   <= periph_wr_data[15:0];
                8'h21: {pwm_polarity[0], pwm_enable[0], pwm_duty[0]} <= periph_wr_data[17:0];
                8'h22: pwm_period[1]   <= periph_wr_data[15:0];
                8'h23: {pwm_polarity[1], pwm_enable[1], pwm_duty[1]} <= periph_wr_data[17:0];
                8'h24: pwm_period[2]   <= periph_wr_data[15:0];
                8'h25: {pwm_polarity[2], pwm_enable[2], pwm_duty[2]} <= periph_wr_data[17:0];
                // CAN: addr 0x30-0x33
                8'h30: can_baud_div    <= periph_wr_data[15:0];
                8'h31: can_enable      <= periph_wr_data[0];
                8'h32: can_acc_id      <= periph_wr_data[28:0];
                8'h33: can_acc_mask    <= periph_wr_data[28:0];
                // SPI 0: addr 0x38
                8'h38: {spi_word_size, spi_cpha, spi_cpol, spi_enable, spi_clk_div} <= periph_wr_data[11:0];
                // LUT mode: addr 0x40
                8'h40: lut_mode       <= periph_wr_data[0];
                // Pin mux: addr 0x48-0x4C (5 x 32-bit words = 160 bits, use 152)
                8'h48: pin_func_cfg[31:0]    <= periph_wr_data;
                8'h49: pin_func_cfg[63:32]   <= periph_wr_data;
                8'h4A: pin_func_cfg[95:64]   <= periph_wr_data;
                8'h4B: pin_func_cfg[127:96]  <= periph_wr_data;
                8'h4C: pin_func_cfg[151:128] <= periph_wr_data[23:0];
                // I/O clamp: addr 0x50-0x54
                8'h50: ioclamp_enable       <= periph_wr_data[0];
                8'h51: ioclamp_filter_en[31:0]  <= periph_wr_data;
                8'h52: ioclamp_output_safe[31:0] <= periph_wr_data;
                8'h53: ioclamp_filter_en[37:32]  <= periph_wr_data[5:0];
                8'h54: ioclamp_output_safe[37:32] <= periph_wr_data[5:0];
                default: ;
            endcase
        end
    end

    // ========================================================
    // Config register read decode
    // ========================================================
    always @(*) begin
        periph_rd_data = 32'd0;
        case (periph_addr)
            8'h00: periph_rd_data = {16'd0, foc_period};
            8'h05: periph_rd_data = {30'd0, foc_fault_clr, foc_enable};
            8'h31: periph_rd_data = {31'd0, can_enable};
            8'h48: periph_rd_data = pin_func_cfg[31:0];
            8'h49: periph_rd_data = pin_func_cfg[63:32];
            8'h4A: periph_rd_data = pin_func_cfg[95:64];
            8'h4B: periph_rd_data = pin_func_cfg[127:96];
            8'h4C: periph_rd_data = {8'd0, pin_func_cfg[151:128]};
            8'h50: periph_rd_data = {31'd0, ioclamp_enable};
            default: periph_rd_data = 32'd0;
        endcase
    end

    // ========================================================
    // Peripheral interconnect wires
    // ========================================================

    // FOC PWM outputs
    wire foc0_ah, foc0_al, foc0_bh, foc0_bl, foc0_ch, foc0_cl, foc0_adc;

    // Fault input (active low), shared across all FOC instances
    wire fault_n = io_in[37]; // Use last pin as fault input (or from fabric)

    // QEI signals
    wire [2:0] qei_pins_0;
    wire [31:0] qei0_position, qei0_velocity;

    // Single PWM outputs
    wire [2:0] pwm_out;

    // CAN signals
    wire can_tx_wire, can_rx_wire;
    wire can_irq;
    wire [1:0] can_error_state;

    // CAN fabric interface
    wire [31:0] can_tx_data  = fabric_to_periph[0*32 +: 32];
    wire [28:0] can_tx_id    = fabric_to_periph[1*32 +: 29];
    wire [3:0]  can_tx_dlc   = fabric_to_periph[1*32+29 +: 3]; // partial
    wire        can_tx_ext   = fabric_to_periph[2*32];
    wire        can_tx_valid = fabric_to_periph[2*32+1];
    wire        can_tx_ready_w;
    wire [31:0] can_rx_data_w;
    wire [28:0] can_rx_id_w;
    wire [3:0]  can_rx_dlc_w;
    wire        can_rx_ext_w;
    wire        can_rx_valid_w;
    wire        can_rx_ready = fabric_to_periph[2*32+2];

    // SPI signals
    wire spi0_sclk_w, spi0_mosi_w, spi0_miso_w, spi0_cs_n_w;
    wire [15:0] spi0_rx_data;
    wire spi0_rx_valid;
    wire spi0_tx_ready;

    // LUT signals
    wire [15:0] lut0_out, lut0_adj;

    // Pin mux and I/O clamp interface
    wire [37:0] pmux_gpio_out, pmux_gpio_oeb;
    wire [37:0] clamped_in, clamped_out, clamped_oeb;
    wire [31:0] fabric_in_pins;

    // ========================================================
    // FOC PWM instance (1)
    // ========================================================
    rfx_foc_pwm u_foc_pwm_0 (
        .clk          (clk),
        .rst_n        (rst_n),
        .cfg_period   (foc_period),
        .cfg_duty_a   (foc_duty_a),
        .cfg_duty_b   (foc_duty_b),
        .cfg_duty_c   (foc_duty_c),
        .cfg_dead_time(foc_dead_time),
        .cfg_enable   (foc_enable),
        .cfg_fault_clr(foc_fault_clr),
        .fault_n      (fault_n),
        .pwm_ah       (foc0_ah),
        .pwm_al       (foc0_al),
        .pwm_bh       (foc0_bh),
        .pwm_bl       (foc0_bl),
        .pwm_ch       (foc0_ch),
        .pwm_cl       (foc0_cl),
        .adc_trigger  (foc0_adc)
    );

    // ========================================================
    // QEI instance (1)
    // ========================================================
    rfx_qei u_qei_0 (
        .clk           (clk),
        .rst_n         (rst_n),
        .qei_a         (qei_pins_0[0]),
        .qei_b         (qei_pins_0[1]),
        .qei_z         (qei_pins_0[2]),
        .cfg_enable    (qei_enable),
        .cfg_z_reset   (qei_z_reset),
        .cfg_vel_window(qei_vel_window),
        .position      (qei0_position),
        .velocity      (qei0_velocity)
    );

    // ========================================================
    // Single PWM instances (3)
    // ========================================================
    genvar pwm_i;
    generate
        for (pwm_i = 0; pwm_i < 3; pwm_i = pwm_i + 1) begin : gen_pwm
            rfx_pwm_single u_pwm (
                .clk         (clk),
                .rst_n       (rst_n),
                .cfg_period  (pwm_period[pwm_i]),
                .cfg_duty    (pwm_duty[pwm_i]),
                .cfg_enable  (pwm_enable[pwm_i]),
                .cfg_polarity(pwm_polarity[pwm_i]),
                .pwm_out     (pwm_out[pwm_i])
            );
        end
    endgenerate

    // ========================================================
    // CAN controller (1)
    // ========================================================
    rfx_can u_can (
        .clk             (clk),
        .rst_n           (rst_n),
        .can_rx          (can_rx_wire),
        .can_tx          (can_tx_wire),
        .cfg_baud_div    (can_baud_div),
        .cfg_enable      (can_enable),
        .cfg_acceptance_id  (can_acc_id),
        .cfg_acceptance_mask(can_acc_mask),
        .tx_data         (can_tx_data),
        .tx_id           (can_tx_id),
        .tx_dlc          (can_tx_dlc),
        .tx_ext          (can_tx_ext),
        .tx_valid        (can_tx_valid),
        .tx_ready        (can_tx_ready_w),
        .rx_data         (can_rx_data_w),
        .rx_id           (can_rx_id_w),
        .rx_dlc          (can_rx_dlc_w),
        .rx_ext          (can_rx_ext_w),
        .rx_valid        (can_rx_valid_w),
        .rx_ready        (can_rx_ready),
        .irq_rx          (can_irq),
        .error_state     (can_error_state)
    );

    assign irq_can_rx = can_irq;

    // ========================================================
    // SPI Master instance (1)
    // ========================================================
    // SPI0 TX data from fabric
    wire [15:0] spi0_tx_data  = fabric_to_periph[3*32 +: 16];
    wire        spi0_tx_valid = fabric_to_periph[3*32+16];

    rfx_spi_master u_spi_0 (
        .clk          (clk),
        .rst_n        (rst_n),
        .spi_sclk     (spi0_sclk_w),
        .spi_mosi     (spi0_mosi_w),
        .spi_miso     (spi0_miso_w),
        .spi_cs_n     (spi0_cs_n_w),
        .cfg_clk_div  (spi_clk_div),
        .cfg_cpol     (spi_cpol),
        .cfg_cpha     (spi_cpha),
        .cfg_word_size(spi_word_size),
        .cfg_enable   (spi_enable),
        .tx_data      (spi0_tx_data),
        .tx_valid     (spi0_tx_valid),
        .tx_ready     (spi0_tx_ready),
        .rx_data      (spi0_rx_data),
        .rx_valid     (spi0_rx_valid)
    );

    // ========================================================
    // Shared LUT instance (1)
    // ========================================================
    // LUT0 addr from fabric
    wire [5:0]  lut0_addr    = fabric_to_periph[6*32 +: 6];
    wire        lut0_wr_en   = fabric_to_periph[6*32+6];
    wire [5:0]  lut0_wr_addr = fabric_to_periph[6*32+7 +: 6];
    wire [15:0] lut0_wr_data = fabric_to_periph[6*32+16 +: 16];

    rfx_shared_lut u_lut_0 (
        .clk        (clk),
        .rst_n      (rst_n),
        .cfg_mode   (lut_mode),
        .addr       (lut0_addr),
        .data_out   (lut0_out),
        .data_out_adj(lut0_adj),
        .wr_en      (lut0_wr_en),
        .wr_addr    (lut0_wr_addr),
        .wr_data    (lut0_wr_data)
    );

    // ========================================================
    // Pin Mux (1)
    // ========================================================
    rfx_pin_mux u_pin_mux (
        .clk          (clk),
        .rst_n        (rst_n),
        .gpio_in      (clamped_in),
        .gpio_out     (pmux_gpio_out),
        .gpio_oeb     (pmux_gpio_oeb),
        .cfg_pin_func (pin_func_cfg),
        .foc_pwm_0    ({foc0_ch, foc0_cl, foc0_bh, foc0_bl, foc0_ah, foc0_al}),
        .qei_0        (qei_pins_0),
        .pwm_single   (pwm_out),
        .can_tx_o     (can_tx_wire),
        .can_rx_i     (can_rx_wire),
        .spi0_sclk    (spi0_sclk_w),
        .spi0_mosi    (spi0_mosi_w),
        .spi0_miso    (spi0_miso_w),
        .spi0_cs_n    (spi0_cs_n_w),
        .fabric_out   (fabric_to_periph[8*32 +: 32]),
        .fabric_in    (fabric_in_pins)
    );

    // ========================================================
    // I/O Clamp (1)
    // ========================================================
    wire any_fault = !fault_n;

    rfx_io_clamp u_io_clamp (
        .clk               (clk),
        .rst_n             (rst_n),
        .cfg_enable        (ioclamp_enable),
        .fault_active      (any_fault),
        .io_in             (io_in),
        .io_out            (pmux_gpio_out),
        .io_oeb            (pmux_gpio_oeb),
        .clamped_in        (clamped_in),
        .clamped_out       (clamped_out),
        .clamped_oeb       (clamped_oeb),
        .cfg_input_filter_en(ioclamp_filter_en),
        .cfg_output_safe   (ioclamp_output_safe)
    );

    // Connect clamped outputs to pads
    assign io_out = clamped_out;
    assign io_oeb = clamped_oeb;

    // Fault IRQ
    assign irq_fault = any_fault;

    // ========================================================
    // Fabric-to-periph output mapping
    // ========================================================
    // Channel 0: CAN RX data
    assign periph_to_fabric[0*32 +: 32] = can_rx_data_w;
    // Channel 1: CAN RX ID + status
    assign periph_to_fabric[1*32 +: 32] = {can_rx_ext_w, can_rx_dlc_w[2:0], can_rx_id_w[27:0]};
    // Channel 2: CAN status
    assign periph_to_fabric[2*32 +: 32] = {26'd0, can_rx_valid_w, can_tx_ready_w, can_error_state, can_rx_dlc_w[3], can_rx_id_w[28]};
    // Channel 3: SPI0 RX
    assign periph_to_fabric[3*32 +: 32] = {14'd0, spi0_rx_valid, spi0_tx_ready, spi0_rx_data};
    // Channel 4: unused (was SPI1)
    assign periph_to_fabric[4*32 +: 32] = 32'd0;
    // Channel 5: unused (was I2C)
    assign periph_to_fabric[5*32 +: 32] = 32'd0;
    // Channel 6: LUT0 output
    assign periph_to_fabric[6*32 +: 32] = {lut0_adj, lut0_out};
    // Channel 7: unused (was LUT1)
    assign periph_to_fabric[7*32 +: 32] = 32'd0;
    // Channel 8: QEI0 position
    assign periph_to_fabric[8*32 +: 32] = qei0_position;
    // Channel 9: QEI0 velocity
    assign periph_to_fabric[9*32 +: 32] = qei0_velocity;
    // Channels 10-13: unused (were QEI1/2)
    assign periph_to_fabric[10*32 +: 32] = 32'd0;
    assign periph_to_fabric[11*32 +: 32] = 32'd0;
    assign periph_to_fabric[12*32 +: 32] = 32'd0;
    assign periph_to_fabric[13*32 +: 32] = 32'd0;
    // Channel 14: Fabric I/O inputs from pins
    assign periph_to_fabric[14*32 +: 32] = fabric_in_pins;
    // Channel 15: FOC ADC triggers + fault status
    assign periph_to_fabric[15*32 +: 32] = {29'd0, any_fault, can_error_state[0], foc0_adc};

endmodule
`default_nettype wire
