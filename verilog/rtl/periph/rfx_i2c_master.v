// SPDX-License-Identifier: Apache-2.0
// RFX-1 I2C Master — 100/400 kHz, clock stretching, repeated START
`default_nettype none
`include "rfx_pkg.v"

module rfx_i2c_master (
    input  wire        clk,
    input  wire        rst_n,
    // I2C open-drain bus
    output reg         i2c_scl_o,
    output reg         i2c_scl_oen,   // active low: 0 = drive low
    output reg         i2c_sda_o,
    output reg         i2c_sda_oen,   // active low: 0 = drive low
    input  wire        i2c_sda_i,
    input  wire        i2c_scl_i,
    // Config
    input  wire [15:0] cfg_clk_div,
    input  wire        cfg_enable,
    // Command interface
    input  wire        cmd_start,
    input  wire        cmd_stop,
    input  wire        cmd_write,
    input  wire        cmd_read,
    input  wire        cmd_ack_bit,   // ACK value to send after read (0=ACK, 1=NACK)
    input  wire [7:0]  tx_data,
    output reg  [7:0]  rx_data,
    output reg         busy,
    output reg         ack_received,
    output reg         done
);

    localparam S_IDLE     = 4'd0;
    localparam S_START1   = 4'd1;
    localparam S_START2   = 4'd2;
    localparam S_DATA     = 4'd3;
    localparam S_DATA_SCL_HIGH = 4'd4;
    localparam S_ACK      = 4'd5;
    localparam S_ACK_SCL_HIGH = 4'd6;
    localparam S_STOP1    = 4'd7;
    localparam S_STOP2    = 4'd8;
    localparam S_STOP3    = 4'd9;

    reg [3:0]  state;
    reg [15:0] clk_cnt;
    reg [3:0]  bit_idx;
    reg [7:0]  shift_reg;
    reg        is_read;
    reg        ack_bit_cfg;

    // SCL/SDA drive helpers: open-drain, so we only drive low
    // oen=0 means drive low, oen=1 means release (high-Z, pulled up externally)
    // scl_o and sda_o are always 0 (we only drive low)

    always @(posedge clk) begin
        i2c_scl_o <= 1'b0;
        i2c_sda_o <= 1'b0;
    end

    // Clock divider
    wire clk_tick = (clk_cnt >= cfg_clk_div);

    always @(posedge clk) begin
        if (!rst_n) begin
            state        <= S_IDLE;
            clk_cnt      <= 16'd0;
            bit_idx      <= 4'd0;
            shift_reg    <= 8'd0;
            rx_data      <= 8'd0;
            busy         <= 1'b0;
            ack_received <= 1'b0;
            done         <= 1'b0;
            i2c_scl_oen  <= 1'b1; // release SCL
            i2c_sda_oen  <= 1'b1; // release SDA
            is_read      <= 1'b0;
            ack_bit_cfg  <= 1'b0;
        end else if (!cfg_enable) begin
            state        <= S_IDLE;
            clk_cnt      <= 16'd0;
            busy         <= 1'b0;
            done         <= 1'b0;
            i2c_scl_oen  <= 1'b1;
            i2c_sda_oen  <= 1'b1;
        end else begin
            done <= 1'b0;

            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    if (cmd_start) begin
                        busy        <= 1'b1;
                        i2c_sda_oen <= 1'b1; // SDA high
                        i2c_scl_oen <= 1'b1; // SCL high
                        clk_cnt     <= 16'd0;
                        state       <= S_START1;
                    end else if (cmd_stop) begin
                        busy        <= 1'b1;
                        i2c_sda_oen <= 1'b0; // SDA low
                        clk_cnt     <= 16'd0;
                        state       <= S_STOP1;
                    end else if (cmd_write) begin
                        busy        <= 1'b1;
                        is_read     <= 1'b0;
                        shift_reg   <= tx_data;
                        bit_idx     <= 4'd0;
                        clk_cnt     <= 16'd0;
                        // Drive first bit
                        i2c_sda_oen <= tx_data[7] ? 1'b1 : 1'b0;
                        i2c_scl_oen <= 1'b0; // SCL low
                        state       <= S_DATA;
                    end else if (cmd_read) begin
                        busy        <= 1'b1;
                        is_read     <= 1'b1;
                        ack_bit_cfg <= cmd_ack_bit;
                        shift_reg   <= 8'd0;
                        bit_idx     <= 4'd0;
                        clk_cnt     <= 16'd0;
                        i2c_sda_oen <= 1'b1; // Release SDA for reading
                        i2c_scl_oen <= 1'b0; // SCL low
                        state       <= S_DATA;
                    end
                end

                // START condition: SDA goes low while SCL is high
                S_START1: begin
                    if (clk_tick) begin
                        i2c_sda_oen <= 1'b0; // SDA low (START)
                        clk_cnt     <= 16'd0;
                        state       <= S_START2;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_START2: begin
                    if (clk_tick) begin
                        i2c_scl_oen <= 1'b0; // SCL low
                        clk_cnt     <= 16'd0;
                        done        <= 1'b1;
                        state       <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                // DATA: shift 8 bits, MSB first
                S_DATA: begin
                    if (clk_tick) begin
                        // SCL low period done, raise SCL
                        i2c_scl_oen <= 1'b1;
                        clk_cnt     <= 16'd0;
                        state       <= S_DATA_SCL_HIGH;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_DATA_SCL_HIGH: begin
                    // Clock stretching: wait for SCL to actually go high
                    if (!i2c_scl_i) begin
                        // Slave is stretching clock, wait
                    end else if (clk_tick) begin
                        // Sample on SCL high (for read)
                        if (is_read) begin
                            shift_reg <= {shift_reg[6:0], i2c_sda_i};
                        end
                        // SCL goes low
                        i2c_scl_oen <= 1'b0;
                        clk_cnt     <= 16'd0;
                        bit_idx     <= bit_idx + 4'd1;

                        if (bit_idx == 4'd7) begin
                            // All 8 bits done, move to ACK
                            if (is_read) begin
                                // Drive ACK/NACK
                                i2c_sda_oen <= ack_bit_cfg ? 1'b1 : 1'b0;
                            end else begin
                                // Release SDA for slave ACK
                                i2c_sda_oen <= 1'b1;
                            end
                            state <= S_ACK;
                        end else begin
                            // Next bit
                            if (!is_read) begin
                                i2c_sda_oen <= shift_reg[6] ? 1'b1 : 1'b0;
                                shift_reg   <= {shift_reg[6:0], 1'b0};
                            end else begin
                                i2c_sda_oen <= 1'b1; // Release SDA
                            end
                            state <= S_DATA;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                // ACK bit
                S_ACK: begin
                    if (clk_tick) begin
                        i2c_scl_oen <= 1'b1; // SCL high
                        clk_cnt     <= 16'd0;
                        state       <= S_ACK_SCL_HIGH;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_ACK_SCL_HIGH: begin
                    if (!i2c_scl_i) begin
                        // Clock stretching
                    end else if (clk_tick) begin
                        if (!is_read) begin
                            // Read ACK from slave: 0=ACK, 1=NACK
                            ack_received <= ~i2c_sda_i;
                        end else begin
                            rx_data <= shift_reg;
                        end
                        i2c_scl_oen <= 1'b0; // SCL low
                        i2c_sda_oen <= 1'b1; // Release SDA
                        done        <= 1'b1;
                        state       <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                // STOP condition: SDA goes high while SCL is high
                S_STOP1: begin
                    if (clk_tick) begin
                        i2c_scl_oen <= 1'b1; // SCL high
                        clk_cnt     <= 16'd0;
                        state       <= S_STOP2;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_STOP2: begin
                    if (clk_tick) begin
                        i2c_sda_oen <= 1'b1; // SDA high (STOP)
                        clk_cnt     <= 16'd0;
                        state       <= S_STOP3;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                S_STOP3: begin
                    if (clk_tick) begin
                        done  <= 1'b1;
                        state <= S_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
