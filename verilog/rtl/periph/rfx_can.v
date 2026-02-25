// SPDX-License-Identifier: Apache-2.0
// RFX-1 CAN 2.0B Controller — TX/RX, bit stuffing, CRC-15, acceptance filter, FIFO
`default_nettype none
`include "rfx_pkg.v"

module rfx_can (
    input  wire        clk,
    input  wire        rst_n,
    // CAN bus
    input  wire        can_rx,
    output reg         can_tx,        // active low = dominant
    // Config
    input  wire [15:0] cfg_baud_div,
    input  wire        cfg_enable,
    input  wire [28:0] cfg_acceptance_id,
    input  wire [28:0] cfg_acceptance_mask,
    // TX fabric interface
    input  wire [31:0] tx_data,
    input  wire [28:0] tx_id,
    input  wire [3:0]  tx_dlc,
    input  wire        tx_ext,
    input  wire        tx_valid,
    output wire        tx_ready,
    // RX fabric interface
    output reg  [31:0] rx_data,
    output reg  [28:0] rx_id,
    output reg  [3:0]  rx_dlc,
    output reg         rx_ext,
    output reg         rx_valid,
    input  wire        rx_ready,
    // Status
    output reg         irq_rx,
    output reg  [1:0]  error_state    // 00=active, 01=warning, 10=passive, 11=bus-off
);

    // ========================================================
    // Bit timing — prescaler generates bit clock
    // ========================================================
    reg [15:0] baud_cnt;
    reg        bit_tick;

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            baud_cnt <= 16'd0;
            bit_tick <= 1'b0;
        end else begin
            if (baud_cnt >= cfg_baud_div) begin
                baud_cnt <= 16'd0;
                bit_tick <= 1'b1;
            end else begin
                baud_cnt <= baud_cnt + 16'd1;
                bit_tick <= 1'b0;
            end
        end
    end

    // ========================================================
    // CAN RX synchronizer
    // ========================================================
    reg [2:0] rx_sync;
    always @(posedge clk) begin
        if (!rst_n) rx_sync <= 3'b111;
        else        rx_sync <= {rx_sync[1:0], can_rx};
    end
    wire rx_bit = rx_sync[2];

    // ========================================================
    // TX FIFO (depth 8)
    // ========================================================
    reg [95:0] tx_fifo [0:7]; // {ext(1), dlc(4), id(29), data(32), padding(31)} -> pack as 96 bits
    reg [2:0]  tx_wr_ptr, tx_rd_ptr;
    reg [3:0]  tx_count;

    wire tx_fifo_full  = (tx_count == 4'd8);
    wire tx_fifo_empty = (tx_count == 4'd0);
    assign tx_ready = cfg_enable && !tx_fifo_full;

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            tx_wr_ptr <= 3'd0;
            tx_rd_ptr <= 3'd0;
            tx_count  <= 4'd0;
        end else begin
            // Simultaneous read/write handled
            case ({(tx_valid && !tx_fifo_full), (tx_pop && !tx_fifo_empty)})
                2'b10: tx_count <= tx_count + 4'd1;
                2'b01: tx_count <= tx_count - 4'd1;
                default: ; // 2'b00 or 2'b11: count unchanged
            endcase

            if (tx_valid && !tx_fifo_full) begin
                tx_fifo[tx_wr_ptr] <= {tx_ext, tx_dlc, tx_id, tx_data, 31'd0};
                tx_wr_ptr <= tx_wr_ptr + 3'd1;
            end
            if (tx_pop && !tx_fifo_empty) begin
                tx_rd_ptr <= tx_rd_ptr + 3'd1;
            end
        end
    end

    wire [95:0] tx_fifo_out = tx_fifo[tx_rd_ptr];
    wire        tx_f_ext    = tx_fifo_out[95];
    wire [3:0]  tx_f_dlc    = tx_fifo_out[94:91];
    wire [28:0] tx_f_id     = tx_fifo_out[90:62];
    wire [31:0] tx_f_data   = tx_fifo_out[61:30];

    // ========================================================
    // RX FIFO (depth 8)
    // ========================================================
    reg [65:0] rx_fifo [0:7]; // {ext(1), dlc(4), id(29), data(32)} = 66 bits
    reg [2:0]  rx_wr_ptr, rx_rd_ptr;
    reg [3:0]  rx_count;

    wire rx_fifo_full  = (rx_count == 4'd8);
    wire rx_fifo_empty = (rx_count == 4'd0);

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            rx_wr_ptr <= 3'd0;
            rx_rd_ptr <= 3'd0;
            rx_count  <= 4'd0;
            rx_valid  <= 1'b0;
            rx_data   <= 32'd0;
            rx_id     <= 29'd0;
            rx_dlc    <= 4'd0;
            rx_ext    <= 1'b0;
            irq_rx    <= 1'b0;
        end else begin
            irq_rx <= 1'b0;

            // Write to RX FIFO (from RX engine)
            if (rx_push && !rx_fifo_full) begin
                rx_fifo[rx_wr_ptr] <= {rx_frame_ext, rx_frame_dlc, rx_frame_id, rx_frame_data};
                rx_wr_ptr <= rx_wr_ptr + 3'd1;
                rx_count  <= rx_count + (rx_ready && !rx_fifo_empty ? 4'd0 : 4'd1);
                irq_rx    <= 1'b1;
            end

            // Read from RX FIFO (fabric side)
            if (!rx_fifo_empty) begin
                rx_valid <= 1'b1;
                rx_ext   <= rx_fifo[rx_rd_ptr][65];
                rx_dlc   <= rx_fifo[rx_rd_ptr][64:61];
                rx_id    <= rx_fifo[rx_rd_ptr][60:32];
                rx_data  <= rx_fifo[rx_rd_ptr][31:0];
                if (rx_ready) begin
                    rx_rd_ptr <= rx_rd_ptr + 3'd1;
                    rx_count  <= rx_count - 4'd1;
                end
            end else begin
                rx_valid <= 1'b0;
            end
        end
    end

    // ========================================================
    // Error counters
    // ========================================================
    reg [8:0] tec, rec; // TX and RX error counters (9-bit to detect >255)

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            tec <= 9'd0;
            rec <= 9'd0;
            error_state <= 2'b00;
        end else begin
            if (tx_error_inc && tec < 9'd256) tec <= tec + 9'd8;
            if (tx_error_dec && tec > 9'd0)   tec <= tec - 9'd1;
            if (rx_error_inc && rec < 9'd256) rec <= rec + 9'd8;
            if (rx_error_dec && rec > 9'd0)   rec <= rec - 9'd1;

            // Error state machine
            if (tec >= 9'd256 || rec >= 9'd256)
                error_state <= 2'b11; // bus-off
            else if (tec >= 9'd128 || rec >= 9'd128)
                error_state <= 2'b10; // error passive
            else if (tec >= 9'd96 || rec >= 9'd96)
                error_state <= 2'b01; // warning
            else
                error_state <= 2'b00; // error active
        end
    end

    // ========================================================
    // CRC-15 calculation
    // x^15 + x^14 + x^10 + x^8 + x^7 + x^4 + x^3 + 1
    // ========================================================
    reg [14:0] crc_reg;
    reg        crc_reset;
    reg        crc_enable;
    reg        crc_bit_in;

    wire crc_next = crc_bit_in ^ crc_reg[14];

    always @(posedge clk) begin
        if (!rst_n || crc_reset) begin
            crc_reg <= 15'd0;
        end else if (crc_enable) begin
            crc_reg[14] <= crc_reg[13] ^ crc_next;
            crc_reg[13] <= crc_reg[12];
            crc_reg[12] <= crc_reg[11];
            crc_reg[11] <= crc_reg[10];
            crc_reg[10] <= crc_reg[9] ^ crc_next;
            crc_reg[9]  <= crc_reg[8];
            crc_reg[8]  <= crc_reg[7] ^ crc_next;
            crc_reg[7]  <= crc_reg[6] ^ crc_next;
            crc_reg[6]  <= crc_reg[5];
            crc_reg[5]  <= crc_reg[4];
            crc_reg[4]  <= crc_reg[3] ^ crc_next;
            crc_reg[3]  <= crc_reg[2] ^ crc_next;
            crc_reg[2]  <= crc_reg[1];
            crc_reg[1]  <= crc_reg[0];
            crc_reg[0]  <= crc_next;
        end
    end

    // ========================================================
    // Bit stuffing encoder (TX)
    // ========================================================
    reg [2:0] stuff_cnt_tx;
    reg       stuff_prev_tx;
    reg       stuffing_active;
    wire      need_stuff_tx = stuffing_active && (stuff_cnt_tx == 3'd5);

    always @(posedge clk) begin
        if (!rst_n || !stuffing_active) begin
            stuff_cnt_tx  <= 3'd0;
            stuff_prev_tx <= 1'b1;
        end else if (bit_tick && tx_shifting) begin
            if (need_stuff_tx) begin
                stuff_cnt_tx  <= 3'd1;
                stuff_prev_tx <= ~stuff_prev_tx;
            end else if (tx_bit_out == stuff_prev_tx) begin
                stuff_cnt_tx <= stuff_cnt_tx + 3'd1;
            end else begin
                stuff_cnt_tx  <= 3'd1;
                stuff_prev_tx <= tx_bit_out;
            end
        end
    end

    // ========================================================
    // Bit stuffing decoder (RX)
    // ========================================================
    reg [2:0] stuff_cnt_rx;
    reg       stuff_prev_rx;
    reg       rx_destuffing;
    wire      is_stuff_bit_rx = rx_destuffing && (stuff_cnt_rx == 3'd5);

    always @(posedge clk) begin
        if (!rst_n || !rx_destuffing) begin
            stuff_cnt_rx  <= 3'd0;
            stuff_prev_rx <= 1'b1;
        end else if (bit_tick && rx_shifting) begin
            if (rx_bit == stuff_prev_rx) begin
                stuff_cnt_rx <= stuff_cnt_rx + 3'd1;
            end else begin
                stuff_cnt_rx  <= 3'd1;
                stuff_prev_rx <= rx_bit;
            end
        end
    end

    // ========================================================
    // TX FSM
    // ========================================================
    localparam TX_IDLE      = 4'd0;
    localparam TX_SOF       = 4'd1;
    localparam TX_ARBITRATION = 4'd2;
    localparam TX_CONTROL   = 4'd3;
    localparam TX_DATA_BITS = 4'd4;
    localparam TX_CRC       = 4'd5;
    localparam TX_CRC_DELIM = 4'd6;
    localparam TX_ACK_SLOT  = 4'd7;
    localparam TX_ACK_DELIM = 4'd8;
    localparam TX_EOF       = 4'd9;
    localparam TX_IFS       = 4'd10;

    reg [3:0]  tx_state;
    reg [7:0]  tx_bit_idx;
    reg        tx_bit_out;
    reg        tx_shifting;
    reg        tx_pop;
    reg        tx_error_inc;
    reg        tx_error_dec;

    // Frame assembly buffer — max standard = 47 bits before data, extended = 67 bits
    // We serialize on-the-fly from FIFO output fields
    reg [127:0] tx_frame_buf;
    reg [7:0]   tx_frame_len;

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            tx_state     <= TX_IDLE;
            tx_bit_idx   <= 8'd0;
            tx_bit_out   <= 1'b1;
            tx_shifting  <= 1'b0;
            tx_pop       <= 1'b0;
            can_tx       <= 1'b1; // recessive
            tx_error_inc <= 1'b0;
            tx_error_dec <= 1'b0;
            stuffing_active <= 1'b0;
            crc_reset    <= 1'b1;
            crc_enable   <= 1'b0;
            tx_frame_buf <= 128'd0;
            tx_frame_len <= 8'd0;
        end else begin
            tx_pop       <= 1'b0;
            tx_error_inc <= 1'b0;
            tx_error_dec <= 1'b0;
            crc_reset    <= 1'b0;

            if (bit_tick) begin
                case (tx_state)
                    TX_IDLE: begin
                        can_tx      <= 1'b1; // recessive
                        tx_shifting <= 1'b0;
                        crc_enable  <= 1'b0;
                        if (!tx_fifo_empty && error_state != 2'b11) begin
                            // Build frame in buffer
                            // SOF (1) + ID (11 or 29) + RTR(1) + IDE(1) + r0(1) + DLC(4) + DATA(0-64)
                            crc_reset <= 1'b1;
                            if (tx_f_ext) begin
                                // Extended frame: SOF + ID[28:18](11) + SRR(1) + IDE(1) + ID[17:0](18) + RTR(1) + r1(1) + r0(1) + DLC(4)
                                tx_frame_buf[127]     <= 1'b0; // SOF
                                tx_frame_buf[126:116] <= tx_f_id[28:18]; // Base ID
                                tx_frame_buf[115]     <= 1'b1; // SRR (recessive)
                                tx_frame_buf[114]     <= 1'b1; // IDE = 1 (extended)
                                tx_frame_buf[113:96]  <= tx_f_id[17:0]; // Extended ID
                                tx_frame_buf[95]      <= 1'b0; // RTR = 0 (data frame)
                                tx_frame_buf[94]      <= 1'b0; // r1
                                tx_frame_buf[93]      <= 1'b0; // r0
                                tx_frame_buf[92:89]   <= tx_f_dlc;
                                tx_frame_buf[88:57]   <= tx_f_data; // up to 32 bits of data (4 bytes)
                                tx_frame_len          <= 8'd39 + {4'd0, tx_f_dlc, 3'd0}; // header + data bits
                                // Limit data to 4 bytes (32 bits) for our 32-bit interface
                                if (tx_f_dlc > 4'd4)
                                    tx_frame_len <= 8'd39 + 8'd32;
                            end else begin
                                // Standard frame: SOF + ID[10:0](11) + RTR(1) + IDE(0)(1) + r0(1) + DLC(4)
                                tx_frame_buf[127]     <= 1'b0; // SOF
                                tx_frame_buf[126:116] <= tx_f_id[10:0]; // Standard ID
                                tx_frame_buf[115]     <= 1'b0; // RTR = 0
                                tx_frame_buf[114]     <= 1'b0; // IDE = 0 (standard)
                                tx_frame_buf[113]     <= 1'b0; // r0
                                tx_frame_buf[112:109] <= tx_f_dlc;
                                tx_frame_buf[108:77]  <= tx_f_data;
                                tx_frame_len          <= 8'd19 + {4'd0, tx_f_dlc, 3'd0};
                                if (tx_f_dlc > 4'd4)
                                    tx_frame_len <= 8'd19 + 8'd32;
                            end
                            tx_bit_idx      <= 8'd0;
                            tx_state        <= TX_SOF;
                            stuffing_active <= 1'b1;
                        end
                    end

                    TX_SOF: begin
                        // Send SOF (dominant)
                        can_tx      <= 1'b0;
                        tx_bit_out  <= 1'b0;
                        tx_shifting <= 1'b1;
                        crc_enable  <= 1'b1;
                        crc_bit_in  <= 1'b0;
                        tx_bit_idx  <= 8'd1;
                        tx_state    <= TX_ARBITRATION;
                    end

                    TX_ARBITRATION, TX_CONTROL, TX_DATA_BITS: begin
                        if (need_stuff_tx) begin
                            // Insert stuff bit
                            can_tx     <= ~stuff_prev_tx;
                            tx_bit_out <= ~stuff_prev_tx;
                        end else begin
                            // Send next frame bit
                            tx_bit_out <= tx_frame_buf[127 - tx_bit_idx];
                            can_tx     <= tx_frame_buf[127 - tx_bit_idx];
                            crc_bit_in <= tx_frame_buf[127 - tx_bit_idx];
                            tx_bit_idx <= tx_bit_idx + 8'd1;

                            if (tx_bit_idx + 8'd1 >= tx_frame_len) begin
                                crc_enable <= 1'b0;
                                tx_bit_idx <= 8'd0;
                                tx_state   <= TX_CRC;
                            end else begin
                                // Transition between sub-states based on position
                                tx_state <= TX_DATA_BITS;
                            end
                        end

                        // Arbitration check: if we send dominant but read recessive, we lost
                        if (!can_tx && rx_bit) begin
                            // Lost arbitration
                            tx_state    <= TX_IDLE;
                            tx_shifting <= 1'b0;
                            can_tx      <= 1'b1;
                            stuffing_active <= 1'b0;
                        end
                    end

                    TX_CRC: begin
                        if (need_stuff_tx) begin
                            can_tx     <= ~stuff_prev_tx;
                            tx_bit_out <= ~stuff_prev_tx;
                        end else begin
                            // Send CRC MSB first
                            tx_bit_out <= crc_reg[14 - tx_bit_idx[3:0]];
                            can_tx     <= crc_reg[14 - tx_bit_idx[3:0]];
                            tx_bit_idx <= tx_bit_idx + 8'd1;
                            if (tx_bit_idx == 8'd14) begin
                                tx_state        <= TX_CRC_DELIM;
                                stuffing_active <= 1'b0;
                                tx_shifting     <= 1'b0;
                            end
                        end
                    end

                    TX_CRC_DELIM: begin
                        can_tx   <= 1'b1; // recessive
                        tx_state <= TX_ACK_SLOT;
                    end

                    TX_ACK_SLOT: begin
                        can_tx <= 1'b1; // recessive (wait for receiver ACK)
                        // Check if ACK received (dominant from receiver)
                        if (!rx_bit) begin
                            tx_error_dec <= 1'b1; // Successful TX
                        end else begin
                            tx_error_inc <= 1'b1; // No ACK
                        end
                        tx_state <= TX_ACK_DELIM;
                    end

                    TX_ACK_DELIM: begin
                        can_tx     <= 1'b1;
                        tx_bit_idx <= 8'd0;
                        tx_state   <= TX_EOF;
                    end

                    TX_EOF: begin
                        can_tx     <= 1'b1; // 7 recessive bits
                        tx_bit_idx <= tx_bit_idx + 8'd1;
                        if (tx_bit_idx == 8'd6) begin
                            tx_state   <= TX_IFS;
                            tx_bit_idx <= 8'd0;
                        end
                    end

                    TX_IFS: begin
                        can_tx     <= 1'b1; // 3 recessive bits (intermission)
                        tx_bit_idx <= tx_bit_idx + 8'd1;
                        if (tx_bit_idx == 8'd2) begin
                            tx_pop   <= 1'b1; // Pop from TX FIFO
                            tx_state <= TX_IDLE;
                        end
                    end

                    default: tx_state <= TX_IDLE;
                endcase
            end
        end
    end

    // ========================================================
    // RX FSM
    // ========================================================
    localparam RX_IDLE      = 4'd0;
    localparam RX_SOF       = 4'd1;
    localparam RX_HEADER    = 4'd2;
    localparam RX_DATA_BITS = 4'd3;
    localparam RX_CRC_BITS  = 4'd4;
    localparam RX_CRC_DELIM = 4'd5;
    localparam RX_ACK_SLOT  = 4'd6;
    localparam RX_ACK_DELIM = 4'd7;
    localparam RX_EOF       = 4'd8;

    reg [3:0]   rx_state;
    reg [7:0]   rx_bit_idx;
    reg         rx_shifting;
    reg         rx_push;
    reg         rx_error_inc;
    reg         rx_error_dec;
    reg [127:0] rx_frame_buf;
    reg         rx_frame_ext;
    reg [28:0]  rx_frame_id;
    reg [3:0]   rx_frame_dlc;
    reg [31:0]  rx_frame_data;
    reg         rx_ide_bit;
    reg [14:0]  rx_crc_received;

    always @(posedge clk) begin
        if (!rst_n || !cfg_enable) begin
            rx_state      <= RX_IDLE;
            rx_bit_idx    <= 8'd0;
            rx_shifting   <= 1'b0;
            rx_push       <= 1'b0;
            rx_error_inc  <= 1'b0;
            rx_error_dec  <= 1'b0;
            rx_frame_buf  <= 128'd0;
            rx_frame_ext  <= 1'b0;
            rx_frame_id   <= 29'd0;
            rx_frame_dlc  <= 4'd0;
            rx_frame_data <= 32'd0;
            rx_destuffing <= 1'b0;
            rx_ide_bit    <= 1'b0;
            rx_crc_received <= 15'd0;
        end else begin
            rx_push      <= 1'b0;
            rx_error_inc <= 1'b0;
            rx_error_dec <= 1'b0;

            if (bit_tick) begin
                case (rx_state)
                    RX_IDLE: begin
                        rx_shifting   <= 1'b0;
                        rx_destuffing <= 1'b0;
                        // Detect SOF: dominant bit on idle bus
                        if (!rx_bit && tx_state == TX_IDLE) begin
                            rx_state      <= RX_HEADER;
                            rx_bit_idx    <= 8'd0;
                            rx_shifting   <= 1'b1;
                            rx_destuffing <= 1'b1;
                            rx_frame_buf  <= 128'd0;
                        end
                    end

                    RX_HEADER: begin
                        if (is_stuff_bit_rx) begin
                            // Discard stuff bit
                        end else begin
                            rx_frame_buf[127 - rx_bit_idx] <= rx_bit;
                            rx_bit_idx <= rx_bit_idx + 8'd1;

                            // After 13 bits we have: ID(11) + RTR(1) + IDE(1)
                            if (rx_bit_idx == 8'd12) begin
                                rx_ide_bit <= rx_bit; // IDE bit
                            end

                            // Standard frame header complete at 18 bits: ID(11)+RTR(1)+IDE(1)+r0(1)+DLC(4)
                            // Extended frame header complete at 38 bits: ID(11)+SRR(1)+IDE(1)+ID(18)+RTR(1)+r1(1)+r0(1)+DLC(4)
                            if (!rx_ide_bit && rx_bit_idx == 8'd18) begin
                                // Standard frame header done
                                rx_frame_ext  <= 1'b0;
                                rx_frame_id   <= {18'd0, rx_frame_buf[127:117]};
                                rx_frame_dlc  <= rx_frame_buf[112:109];
                                rx_bit_idx    <= 8'd0;
                                if (rx_frame_buf[112:109] == 4'd0) begin
                                    rx_state <= RX_CRC_BITS;
                                end else begin
                                    rx_state <= RX_DATA_BITS;
                                end
                            end else if (rx_ide_bit && rx_bit_idx == 8'd38) begin
                                // Extended frame header done
                                rx_frame_ext  <= 1'b1;
                                rx_frame_id   <= {rx_frame_buf[127:117], rx_frame_buf[113:96]};
                                rx_frame_dlc  <= rx_frame_buf[92:89];
                                rx_bit_idx    <= 8'd0;
                                if (rx_frame_buf[92:89] == 4'd0) begin
                                    rx_state <= RX_CRC_BITS;
                                end else begin
                                    rx_state <= RX_DATA_BITS;
                                end
                            end
                        end
                    end

                    RX_DATA_BITS: begin
                        if (is_stuff_bit_rx) begin
                            // Discard stuff bit
                        end else begin
                            rx_frame_data <= {rx_frame_data[30:0], rx_bit};
                            rx_bit_idx <= rx_bit_idx + 8'd1;
                            // Data length: min(dlc, 4) * 8 bits (limited to 32 bits)
                            if (rx_bit_idx + 8'd1 >= {4'd0, (rx_frame_dlc > 4'd4 ? 4'd4 : rx_frame_dlc), 3'd0}) begin
                                rx_bit_idx <= 8'd0;
                                rx_state   <= RX_CRC_BITS;
                            end
                        end
                    end

                    RX_CRC_BITS: begin
                        if (is_stuff_bit_rx) begin
                            // Discard stuff bit
                        end else begin
                            rx_crc_received <= {rx_crc_received[13:0], rx_bit};
                            rx_bit_idx <= rx_bit_idx + 8'd1;
                            if (rx_bit_idx == 8'd14) begin
                                rx_destuffing <= 1'b0;
                                rx_state      <= RX_CRC_DELIM;
                            end
                        end
                    end

                    RX_CRC_DELIM: begin
                        // Expect recessive
                        if (rx_bit) begin
                            rx_state <= RX_ACK_SLOT;
                        end else begin
                            rx_error_inc <= 1'b1;
                            rx_state     <= RX_IDLE;
                        end
                    end

                    RX_ACK_SLOT: begin
                        // Send ACK (dominant) if CRC matched
                        // For now, always ACK received frames
                        rx_state <= RX_ACK_DELIM;
                    end

                    RX_ACK_DELIM: begin
                        rx_bit_idx <= 8'd0;
                        rx_state   <= RX_EOF;
                    end

                    RX_EOF: begin
                        rx_bit_idx <= rx_bit_idx + 8'd1;
                        if (rx_bit_idx == 8'd6) begin
                            // Frame complete, check acceptance filter
                            if ((rx_frame_id & cfg_acceptance_mask) == (cfg_acceptance_id & cfg_acceptance_mask)) begin
                                rx_push      <= 1'b1;
                                rx_error_dec <= 1'b1;
                            end
                            rx_state <= RX_IDLE;
                        end else if (!rx_bit) begin
                            // EOF should be all recessive
                            rx_error_inc <= 1'b1;
                            rx_state     <= RX_IDLE;
                        end
                    end

                    default: rx_state <= RX_IDLE;
                endcase
            end
        end
    end

endmodule
`default_nettype wire
