// SPDX-License-Identifier: Apache-2.0
// RFX-1 Context SRAM — 2x sky130_sram_2kbyte_1rw1r_32x512_8 banks
// Port A: read/write (Wishbone), Port B: read-only (config controller)
// Total: 1024 words addressable, 32-bit wide
`default_nettype none
`include "rfx_pkg.v"

module rfx_ctx_sram (
    input  wire        clk,
    input  wire        rst_n,

    // Port A — Wishbone read/write (synchronous read, 1-cycle latency)
    input  wire        a_wr_en,
    input  wire [9:0]  a_addr,      // 0–1023
    input  wire [31:0] a_wr_data,
    output wire [31:0] a_rd_data,

    // Port B — Config controller read-only (synchronous)
    input  wire [9:0]  b_addr,
    output wire [31:0] b_rd_data
);

    // Bank select: addr[9] selects one of 2 banks
    // Bank address: addr[8:0] selects word within bank (512 words each)

    wire       a_bank_sel = a_addr[9];
    wire [8:0] a_bank_addr = a_addr[8:0];
    wire       b_bank_sel = b_addr[9];
    wire [8:0] b_bank_addr = b_addr[8:0];

    // Per-bank chip select (active-low)
    wire [1:0] a_csb;
    wire [1:0] b_csb;

    // Per-bank read data
    wire [31:0] bank_a_dout [0:1];
    wire [31:0] bank_b_dout [0:1];

    // Registered bank select for output mux (data available 1 cycle after address)
    reg a_bank_sel_r;
    reg b_bank_sel_r;

    always @(posedge clk) begin
        a_bank_sel_r <= a_bank_sel;
        b_bank_sel_r <= b_bank_sel;
    end

    // Generate 2 SRAM banks
    genvar i;
    generate
        for (i = 0; i < 2; i = i + 1) begin : gen_bank
            // Port 0 (RW): chip select active when this bank is addressed
            // Port 1 (R): chip select active when this bank is addressed
            assign a_csb[i] = ~(a_bank_sel == i[0]);
            assign b_csb[i] = ~(b_bank_sel == i[0]);

            sky130_sram_2kbyte_1rw1r_32x512_8 u_sram (
            `ifdef USE_POWER_PINS
                .vccd1  (vccd1),
                .vssd1  (vssd1),
            `endif
                // Port 0: RW (Wishbone)
                .clk0   (clk),
                .csb0   (a_csb[i]),
                .web0   (~a_wr_en),        // active-low write enable
                .wmask0 (4'b1111),          // always write full word
                .addr0  (a_bank_addr),
                .din0   (a_wr_data),
                .dout0  (bank_a_dout[i]),

                // Port 1: R (Config controller)
                .clk1   (clk),
                .csb1   (b_csb[i]),
                .addr1  (b_bank_addr),
                .dout1  (bank_b_dout[i])
            );
        end
    endgenerate

    // Output mux: select read data from correct bank (using registered bank select)
    assign a_rd_data = bank_a_dout[a_bank_sel_r];
    assign b_rd_data = bank_b_dout[b_bank_sel_r];

endmodule
`default_nettype wire
