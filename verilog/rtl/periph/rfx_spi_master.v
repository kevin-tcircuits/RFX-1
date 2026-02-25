// SPDX-License-Identifier: Apache-2.0
// RFX-1 SPI Master — All CPOL/CPHA modes, 8/16-bit
`default_nettype none
`include "rfx_pkg.v"

module rfx_spi_master (
    input  wire        clk,
    input  wire        rst_n,
    // SPI bus
    output reg         spi_sclk,
    output reg         spi_mosi,
    input  wire        spi_miso,
    output reg         spi_cs_n,
    // Config
    input  wire [7:0]  cfg_clk_div,
    input  wire        cfg_cpol,
    input  wire        cfg_cpha,
    input  wire        cfg_word_size,   // 0=8-bit, 1=16-bit
    input  wire        cfg_enable,
    // TX interface
    input  wire [15:0] tx_data,
    input  wire        tx_valid,
    output reg         tx_ready,
    // RX interface
    output reg  [15:0] rx_data,
    output reg         rx_valid
);

    localparam S_IDLE    = 2'd0;
    localparam S_LEADING = 2'd1;
    localparam S_TRAILING= 2'd2;
    localparam S_DONE    = 2'd3;

    reg [1:0]  state;
    reg [7:0]  clk_cnt;
    reg [4:0]  bit_cnt;
    reg [15:0] shift_out;
    reg [15:0] shift_in;
    wire [4:0] num_bits = cfg_word_size ? 5'd16 : 5'd8;

    // SCLK idle level
    wire sclk_idle = cfg_cpol;

    always @(posedge clk) begin
        if (!rst_n) begin
            state     <= S_IDLE;
            spi_sclk  <= 1'b0;
            spi_mosi  <= 1'b0;
            spi_cs_n  <= 1'b1;
            tx_ready  <= 1'b0;
            rx_valid  <= 1'b0;
            rx_data   <= 16'd0;
            clk_cnt   <= 8'd0;
            bit_cnt   <= 5'd0;
            shift_out <= 16'd0;
            shift_in  <= 16'd0;
        end else if (!cfg_enable) begin
            state     <= S_IDLE;
            spi_sclk  <= cfg_cpol;
            spi_mosi  <= 1'b0;
            spi_cs_n  <= 1'b1;
            tx_ready  <= 1'b0;
            rx_valid  <= 1'b0;
            clk_cnt   <= 8'd0;
            bit_cnt   <= 5'd0;
        end else begin
            rx_valid <= 1'b0;
            tx_ready <= 1'b0;

            case (state)
                S_IDLE: begin
                    spi_sclk <= sclk_idle;
                    spi_cs_n <= 1'b1;
                    tx_ready <= 1'b1;
                    if (tx_valid && tx_ready) begin
                        tx_ready  <= 1'b0;
                        shift_out <= cfg_word_size ? tx_data : {tx_data[7:0], 8'd0};
                        shift_in  <= 16'd0;
                        bit_cnt   <= 5'd0;
                        clk_cnt   <= 8'd0;
                        spi_cs_n  <= 1'b0;
                        spi_sclk  <= sclk_idle;
                        // CPHA=0: put data on MOSI before first edge
                        if (!cfg_cpha) begin
                            spi_mosi <= cfg_word_size ? tx_data[15] : tx_data[7];
                        end
                        state <= S_LEADING;
                    end
                end

                S_LEADING: begin
                    // Wait for half-period, then toggle SCLK (leading edge)
                    if (clk_cnt >= cfg_clk_div) begin
                        clk_cnt  <= 8'd0;
                        spi_sclk <= ~spi_sclk;
                        if (cfg_cpha) begin
                            // CPHA=1: shift out on leading edge
                            spi_mosi <= shift_out[15];
                        end else begin
                            // CPHA=0: sample on leading edge
                            shift_in <= {shift_in[14:0], spi_miso};
                        end
                        state <= S_TRAILING;
                    end else begin
                        clk_cnt <= clk_cnt + 8'd1;
                    end
                end

                S_TRAILING: begin
                    // Wait for half-period, then toggle SCLK (trailing edge)
                    if (clk_cnt >= cfg_clk_div) begin
                        clk_cnt  <= 8'd0;
                        spi_sclk <= ~spi_sclk;
                        if (cfg_cpha) begin
                            // CPHA=1: sample on trailing edge
                            shift_in <= {shift_in[14:0], spi_miso};
                        end else begin
                            // CPHA=0: shift out on trailing edge
                            shift_out <= {shift_out[14:0], 1'b0};
                            spi_mosi  <= shift_out[14];
                        end

                        if (cfg_cpha) begin
                            shift_out <= {shift_out[14:0], 1'b0};
                        end

                        bit_cnt <= bit_cnt + 5'd1;
                        if (bit_cnt + 5'd1 >= num_bits) begin
                            state <= S_DONE;
                        end else begin
                            state <= S_LEADING;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 8'd1;
                    end
                end

                S_DONE: begin
                    spi_cs_n <= 1'b1;
                    spi_sclk <= sclk_idle;
                    rx_data  <= cfg_word_size ? shift_in : {8'd0, shift_in[7:0]};
                    rx_valid <= 1'b1;
                    state    <= S_IDLE;
                end
            endcase
        end
    end

endmodule
`default_nettype wire
