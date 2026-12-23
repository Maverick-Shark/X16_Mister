// X16 fast side, 100 MHz. The CPU bridge in ext_ram_sdram keeps the
// request payload stable until ack_tgl crosses back into the CPU clock.
// Chip 1 holds the native bank addresses. Chip 2 holds linear bitmap bytes.
module x16_psram (
    input wire clk, reset_n,
    input wire req_tgl, lat_we,
    input wire [24:0] lat_addr,
    input wire [7:0] lat_wdata,
    output reg ack_tgl,
    output reg [7:0] rd_data_f,

    input wire ld_wr, bk_rd,
    input wire [24:0] ld_addr, bk_addr,
    input wire [7:0] ld_data,
    output wire ld_busy,
    output reg [7:0] bk_rdata,
    output reg bk_ack, wr_snoop,
    output reg [24:0] wr_snoop_addr,

    input wire fb_go,
    input wire [23:0] fb_base,
    input wire [10:0] fb_len,
    output wire fb_valid, fb_done,
    output wire [15:0] fb_word,
    input wire blit_start,
    input wire [19:0] blit_src, blit_dst, blit_len,
    output reg blit_done,

    input wire scanclk, clk_cap, pll_locked, phase_done,
    output wire phase_en, updn, calibrated, ld_pending,
    output wire [4:0] cntsel,
    output wire PSRAM_CE_N, PSRAM2_CE_N,
    output wire [3:0] PSRAM_SIO_OUT, PSRAM_SIO_OE, PSRAM2_SIO_OUT, PSRAM2_SIO_OE,
    input wire [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN
);
    // Calibration is independent of CPU, OSD and download resets. Retry
    // cold/warm chip initialization if the two eyes do not overlap.
    wire cal_done, cal_fail;
    reg [3:0] power = 0;
    always @(posedge clk or negedge pll_locked)
        if (!pll_locked) power <= 0;
        else if (cal_done && cal_fail) power <= 0;
        else power <= {power[2:0],1'b1};
    wire phy_reset_n = power[3];
    assign calibrated = phy_reset_n && cal_done && !cal_fail;

    wire ready1, ready2, crd1, crd2, cwe1, cwe2;
    wire [15:0] dout1, dout2, cdin;
    wire [22:0] caddr;
    wire [1:0] cwtbt;
    wire [2:0] cap_c;
    wire step_req, step_up, step_done, step_err;
    reg clk_det;
    always @(posedge clk_cap) clk_det <= clk;

    // The test words sit in the hole between HiRAM and cart, and beyond
    // the end of the bitmap on the other chip. C4 = capture clock.
    psram_cal3 #(.BASE_ADDR(23'h300000), .S(32)) cal (
        .clk(clk), .rst_n(phy_reset_n), .recal(1'b0),
        .ready1(ready1), .dout1(dout1), .rd1(crd1), .we1(cwe1),
        .ready2(ready2), .dout2(dout2), .rd2(crd2), .we2(cwe2),
        .addr(caddr), .wtbt(cwtbt), .din(cdin), .cap_c(cap_c),
        .dps_req_tgl(step_req), .dps_req_up(step_up),
        .dps_done_tgl(step_done), .dps_err(step_err),
        .clk_det(clk_det), .done(cal_done), .fail(cal_fail)
    );
    psram_dps #(.CNTSEL(5'd4)) dps (
        .scanclk(scanclk), .rst_n(phy_reset_n),
        .req_tgl(step_req), .req_up(step_up), .done_tgl(step_done),
        .err(step_err), .phase_en(phase_en), .updn(updn),
        .cntsel(cntsel), .phase_done(phase_done)
    );

    reg [1:0] req_sync;
    wire cpu_pending = req_sync[1] != ack_tgl;
    wire cpu_bitmap = lat_addr[23];
    wire run = reset_n && calibrated;

    // The HPS cannot pause mid-sector. A full 512 bytes can arrive once
    // cart_backer saw !ld_busy, even if chip 1 is unavailable throughout.
    // The raw ioctl loader and eject wipe honour ld_busy on each byte.
    reg [30:0] fifo [0:1023];
    reg [9:0] head, tail;
    reg [30:0] front;
    reg [10:0] queued;
    reg bk_pending;
    reg [22:0] bk_latched;
    localparam IDLE=0, CPU=1, LOAD=2, BACKUP=3, SCAN=4, COPY_RD=5, COPY_WR=6;
    reg [2:0] owner1, owner2;
    wire push = ld_wr && ld_addr >= 25'h480000 && ld_addr < 25'h800000;
    assign ld_busy = (queued >= 4);
    assign ld_pending = push || (queued != 0) || (owner1 == LOAD);

    // Prefetch the FIFO head into a register to infer synchronous block RAM.
    // Wait a cycle after a pop or an empty-to-nonempty transition.
    reg front_valid;
    wire free1 = run && ready1 && owner1 == IDLE;
    wire pop = free1 && front_valid;
    wire save = free1 && queued == 0 && bk_pending;
    wire cpu1 = free1 && queued == 0 && !bk_pending && cpu_pending && !cpu_bitmap;
    wire [22:0] addr1 = pop ? front[30:8] : save ? bk_latched : lat_addr[22:0];
    wire [7:0] data1 = pop ? front[7:0] : lat_wdata;
    always @(posedge clk) begin
        if (push) fifo[tail] <= {ld_addr[22:0],ld_data};
        front <= fifo[head];
    end

    psram #(.LEAN(1), .NEG_LAUNCH(1)) psram1 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .ce_n(PSRAM_CE_N), .sio_out(PSRAM_SIO_OUT),
        .sio_oe(PSRAM_SIO_OE), .sio_in(PSRAM_SIO_IN),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready1),
        .addr(calibrated ? addr1 : caddr), .wtbt(calibrated ? 2'b00 : cwtbt),
        .rd(calibrated ? save || (cpu1 && !lat_we) : crd1),
        .we(calibrated ? pop || (cpu1 && lat_we) : cwe1),
        .din(calibrated ? {8'd0,data1} : cdin), .dout(dout1),
        .burst(1'b0)
    );

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            head <= 0; tail <= 0; queued <= 0; front_valid <= 0;
            owner1 <= IDLE; bk_pending <= 0; bk_latched <= 0;
            bk_ack <= 0; bk_rdata <= 0;
            wr_snoop <= 0; wr_snoop_addr <= 0;
        end else begin
            front_valid <= queued != 0 && !pop;
            if (push) tail <= tail + 1'b1;
            if (pop) head <= head + 1'b1;
            queued <= queued + push - pop;
            if (bk_rd) begin
                bk_pending <= 1;
                bk_latched <= bk_addr[22:0];
            end
            bk_ack <= 0;
            wr_snoop <= 0;
            if (pop) owner1 <= LOAD;
            else if (save) begin
                owner1 <= BACKUP;
                bk_pending <= 0;
            end else if (cpu1) begin
                owner1 <= CPU;
                wr_snoop <= lat_we && lat_addr[22];
                wr_snoop_addr <= lat_addr;
            end else if (ready1) begin
                owner1 <= IDLE;
                if (owner1 == BACKUP) begin
                    bk_rdata <= dout1[7:0];
                    bk_ack <= 1;
                end
            end
        end
    end

    // VERA2's old odd/even SDRAM plane bit becomes the byte select.
    // The scanout engine asks for 320 or 160 *words*. A 32-byte aligned
    // burst cannot cross a 1 KiB PSRAM page. Permit one CPU or blitter
    // operation between bursts so a busy bitmap port cannot starve video.
    reg [18:0] line_addr;
    reg [10:0] left;
    reg video_turn, bursting;
    reg [1:0] start_sync;
    reg start_seen, writing;
    reg [19:0] src, dst, remaining;
    reg [7:0] copy_byte;
    wire free2 = run && ready2 && owner2 == IDLE;
    wire want_cpu2 = cpu_pending && cpu_bitmap;
    wire scan = free2 && left != 0 &&
                (video_turn || (!want_cpu2 && remaining == 0));
    wire cpu2 = free2 && !scan && want_cpu2;
    wire copy = free2 && !scan && !want_cpu2 && remaining != 0;
    wire burst = scan && left >= 16 && line_addr[3:0] == 0;
    wire [19:0] addr2 = scan ? {line_addr,1'b0} :
                        cpu2 ? {lat_addr[18:0],lat_addr[24]} :
                        writing ? dst : src;
    wire burst_valid;
    wire [15:0] burst_word;
    psram #(.LEAN(1), .NEG_LAUNCH(1)) psram2 (
        .clk(clk), .reset(!phy_reset_n), .init(!pll_locked),
        .ce_n(PSRAM2_CE_N), .sio_out(PSRAM2_SIO_OUT),
        .sio_oe(PSRAM2_SIO_OE), .sio_in(PSRAM2_SIO_IN),
        .clk_cap(clk_cap), .cap_sel(cap_c), .ready(ready2),
        .addr(calibrated ? {3'b0,addr2} : caddr),
        .wtbt(calibrated ? {2{scan}} : cwtbt),
        .rd(calibrated ? scan || (cpu2 && !lat_we) || (copy && !writing) : crd2),
        .we(calibrated ? (cpu2 && lat_we) || (copy && writing) : cwe2),
        .din(calibrated ? {8'd0,cpu2 ? lat_wdata : copy_byte} : cdin),
        .dout(dout2), .burst(burst),
        .burst_valid(burst_valid), .burst_word(burst_word)
    );

    assign fb_valid = owner2 == SCAN && (bursting ? burst_valid : ready2);
    assign fb_done = fb_valid && left == 1;
    assign fb_word = bursting ? burst_word : dout2;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            line_addr <= 0; left <= 0; video_turn <= 1; bursting <= 0;
            start_sync <= 0; start_seen <= 0; blit_done <= 0;
            src <= 0; dst <= 0; remaining <= 0; copy_byte <= 0;
            owner2 <= IDLE; writing <= 0;
        end else begin
            start_sync <= {start_sync[0],blit_start};
            if (start_sync[1] != start_seen && remaining == 0) begin
                start_seen <= start_sync[1];
                src <= blit_src; dst <= blit_dst; remaining <= blit_len;
                // BCTRL marks even a zero-length command busy until acknowledged.
                if (blit_len == 0) blit_done <= ~blit_done;
            end
            if (fb_go && left == 0) begin
                line_addr <= fb_base[18:0]; left <= fb_len;
            end else if (fb_valid) begin
                line_addr <= line_addr + 1'b1; left <= left - 1'b1;
            end
            if (scan) begin
                owner2 <= SCAN; bursting <= burst; video_turn <= 0;
            end else if (cpu2 || copy) begin
                owner2 <= cpu2 ? CPU : writing ? COPY_WR : COPY_RD;
                video_turn <= 1;
            end else if (ready2) begin
                owner2 <= IDLE;
                if (owner2 == COPY_RD) begin
                    copy_byte <= dout2[7:0]; writing <= 1;
                end else if (owner2 == COPY_WR) begin
                    writing <= 0;
                    src <= src + 1'b1; dst <= dst + 1'b1;
                    remaining <= remaining - 1'b1;
                    if (remaining == 1) blit_done <= ~blit_done;
                end
            end
        end
    end

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            req_sync <= 0; ack_tgl <= 0; rd_data_f <= 0;
        end else begin
            req_sync <= {req_sync[0],req_tgl};
            if (owner1 == CPU && ready1) begin
                ack_tgl <= req_sync[1];
                rd_data_f <= dout1[7:0];
            end else if (owner2 == CPU && ready2) begin
                ack_tgl <= req_sync[1];
                rd_data_f <= dout2[7:0];
            end
        end
    end
endmodule
