`timescale 1ns/1ps
module tb_ch96 #(parameter RETRY=0);
    reg clk=0, sdram_clk=0, scanclk=0, clk_cap=0, pll_locked=0, reset_n=0;
    always #62.5 clk = !clk;
    always #5 sdram_clk = !sdram_clk;
    always #10 scanclk = !scanclk;

    // Model the phase increment on PLL output C4. One device is cold,
    // the other was left in QPI by a previously loaded core.
    wire phase_en, updn, calibrated, ld_pending;
    wire [4:0] cntsel;
    wire phase_done = !phase_en;
    real phase = 1.5625;
    always @(posedge phase_en) begin
        if (cntsel !== 4) $fatal(1,"wrong DPS counter");
        phase = phase + (updn ? 0.15625 : -0.15625);
    end
    always @(sdram_clk) clk_cap <= #(phase) sdram_clk;

    wire PSRAM_CE_N, PSRAM2_CE_N;
    tri0 [3:0] PSRAM_SIO_IN, PSRAM2_SIO_IN;
    wire [3:0] PSRAM_SIO_OUT, PSRAM2_SIO_OUT;
    wire [3:0] PSRAM_SIO_OE, PSRAM2_SIO_OE;
    for (genvar i=0; i<4; i=i+1) begin
        assign PSRAM_SIO_IN[i] = PSRAM_SIO_OE[i] ? PSRAM_SIO_OUT[i] : 1'bz;
        assign PSRAM2_SIO_IN[i] = PSRAM2_SIO_OE[i] ? PSRAM2_SIO_OUT[i] : 1'bz;
    end
    aps6404l_model #(.TACLK_NS(2.0), .MISS_35(RETRY)) banked (
        .sclk(sdram_clk), .ce_n(PSRAM_CE_N), .sio(PSRAM_SIO_IN));
    aps6404l_model #(.TACLK_NS(5.5), .START_QPI(1)) bitmap (
        .sclk(sdram_clk), .ce_n(PSRAM2_CE_N), .sio(PSRAM2_SIO_IN));

    reg cs=0, we=0;
    reg [24:0] byte_addr=0;
    reg [7:0] wr_data=0;
    wire [7:0] rd_data, bk_rdata;
    wire ready, ld_busy, bk_ack, wr_snoop;
    wire [24:0] wr_snoop_addr;
    reg fb_go=0, blit_start=0;
    reg [23:0] fb_base=0;
    reg [10:0] fb_len=0;
    reg [19:0] blit_src=0, blit_dst=0, blit_len=0;
    wire blit_done, fb_done, fb_valid;
    wire [15:0] fb_word;
    reg ioctl_wr=0;
    reg [24:0] ioctl_addr=0;
    reg [7:0] ioctl_data=0;
    wire restore_wr, bk_rd;
    wire [24:0] restore_addr, bk_addr;
    wire [7:0] restore_data;
    wire ld_wr = ioctl_wr || restore_wr;
    wire [24:0] ld_addr = ioctl_wr ? ioctl_addr : restore_addr;
    wire [7:0] ld_data = ioctl_wr ? ioctl_data : restore_data;
    ext_ram_sdram dut (.*);
    // Keep every phase and coarse position in the sweep, shorten the pattern.
    defparam dut.mem.cal.PASSES = 1;
    defparam dut.mem.cal.N_WORDS = 4;
    reg img_mounted=0, img_readonly=0, typed_mode=0;
    reg [63:0] img_size=1024;
    wire [31:0] sd_lba;
    wire [5:0] sd_blk_cnt;
    wire sd_rd, sd_wr, restoring;
    reg sd_ack=0, sd_buff_wr=0;
    reg [13:0] sd_buff_addr=0;
    reg [7:0] sd_buff_dout=0;
    wire [7:0] sd_buff_din;
    wire [255:0] cart_wmask;
    cart_backer #(.RESTORE_SECTORS(1), .SAVE_DELAY(1000)) cart (
        .clk(sdram_clk), .rst_ld_wr(restore_wr), .rst_ld_addr(restore_addr),
        .rst_ld_data(restore_data), .*
    );

    task automatic store_byte(input [24:0] a,input [7:0] v);
        begin
            @(negedge clk); cs=1; we=1; byte_addr=a; wr_data=v;
            do @(posedge clk); while (!ready);
            @(negedge clk); cs=0; we=0;
        end
    endtask
    task automatic check_byte(input [24:0] a,input [7:0] v);
        begin
            @(negedge clk); cs=1; we=0; byte_addr=a;
            do @(posedge clk); while (!ready);
            if (rd_data !== v) $fatal(1,"%h got %h expected %h",a,rd_data,v);
            @(negedge clk); cs=0;
        end
    endtask
    function automatic [24:0] fb(input [19:0] a);
        fb={a[0],5'b10000,a[19:1]};
    endfunction
    integer cycles=0, failed_sweeps=0;
    always @(posedge dut.mem.cal_fail) failed_sweeps=failed_sweeps+1;
    always @(posedge sdram_clk) begin
        cycles <= cycles + 1;
        if (dut.mem.queued > 1024) $fatal(1,"FIFO overflow");
        if (failed_sweeps > RETRY) $fatal(1,"calibration failed");
        if (cycles > 2000000) $fatal(1,"timeout");
    end

    function automatic [7:0] pattern(input integer offset);
        pattern=offset[7:0] ^ offset[15:8] ^ 8'h63;
    endfunction

    task automatic scan_line(input integer first, input integer count);
        integer i, start_cycle, prev_cycle;
        begin
            @(negedge sdram_clk);
            fb_go=1; fb_base='h800000+first; fb_len=count;
            start_cycle=cycles; prev_cycle=cycles;
            @(negedge sdram_clk); fb_go=0;
            for (i=0;i<count;i=i+1) begin
                do @(posedge sdram_clk); while (!fb_valid);
                if (fb_word !== {pattern(2*(first+i)+1),pattern(2*(first+i))})
                    $fatal(1,"bad scan word %0d data %h",first+i,fb_word);
                if (fb_done !== (i==count-1)) $fatal(1,"misplaced line end");
                if (cycles-prev_cycle<4) $fatal(1,"pixel unpacker overrun");
                prev_cycle=cycles;
            end
            if (cycles-start_cycle>=3200) $fatal(1,"line missed deadline");
            $display("PASS scan %0d words in %0d/3200 clocks",count,cycles-start_cycle);
        end
    endtask

    task automatic send_sector(input integer sector, input bit typed);
        integer i;
        begin
            wait(sd_rd);
            if (sd_lba!==sector || sd_blk_cnt!==0) $fatal(1,"bad SD read request");
            @(negedge sdram_clk); sd_ack=1;
            @(negedge sdram_clk);
            // The complete sector arrives with no gap between bytes.
            for(i=0;i<512;i=i+1) begin
                sd_buff_wr=1; sd_buff_addr=i;
                sd_buff_dout=pattern(sector*512+i);
                if (typed && i<480) begin
                    if (i<16) sd_buff_dout=magic[(15-i)*8+:8];
                    else sd_buff_dout=(i==258) ? 3 : 0;
                end
                @(negedge sdram_clk);
            end
            sd_buff_wr=0; sd_ack=0;
            @(negedge sdram_clk);
        end
    endtask
    localparam [127:0] magic={"CX16 CARTRIDGE",8'h0d,8'h0a};
    task automatic mount(input bit typed);
        begin
            @(negedge sdram_clk);
            img_size=typed ? 512 : 1024;
            typed_mode=typed; img_mounted=1;
            @(negedge sdram_clk); img_mounted=0;
            send_sector(0,typed);
            if (!typed) send_sector(1,typed);
            wait(!restoring && !ld_pending);
        end
    endtask
    integer k;
    initial begin
        #200 pll_locked=1;
        wait(calibrated);
        if (failed_sweeps != RETRY) $fatal(1,"sweep count");
        $display("PASS calibration c=%d phase=%f",dut.mem.cap_c,phase);
        repeat (4) @(negedge clk);
        reset_n=1;
        repeat (3) @(negedge clk);
        store_byte('h004000,'h12); store_byte('h1fffff,'h34);
        store_byte('h480000,'h56); store_byte('h7fffff,'h78);
        store_byte(fb(0),'h9a); store_byte(fb(1),'hbc);
        store_byte(fb('hfffff),'hde);
        check_byte('h004000,'h12); check_byte('h1fffff,'h34);
        check_byte('h480000,'h56); check_byte('h7fffff,'h78);
        check_byte(fb(0),'h9a); check_byte(fb(1),'hbc);
        check_byte(fb('hfffff),'hde);
        $display("PASS CPU/HiRAM/cart/bitmap address boundaries");
        // Check the physical wire order independently of CPU readback.
        if (bitmap.mem[0]!==8'h9a || bitmap.mem[1]!==8'hbc ||
            banked.mem['h7fffff]!==8'h78 || bitmap.mem['hfffff]!==8'hde)
            $fatal(1,"wrong physical addresses");

        // F2 stream right to the end of bank 255, including FIFO stalls.
        @(negedge sdram_clk);
        for (k=0;k<256;k=k+1) begin
            while (ld_busy) @(negedge sdram_clk);
            ioctl_wr=1; ioctl_addr='h7fff00+k; ioctl_data=pattern(k);
            @(negedge sdram_clk); ioctl_wr=0;
        end
        wait (!ld_pending);
        for (k=0;k<256;k=k+1)
            if (banked.mem['h7fff00+k]!==pattern(k)) $fatal(1,"F2 offset %0d",k);
        check_byte('h7fffff,pattern(255));
        $display("PASS raw loader backpressure and final drain");

        // A sparse typed image places the first payload at bank 34.
        mount(1);
        if (!cart_wmask[34] || cart_wmask[32]) $fatal(1,"cartridge mask");
        check_byte('h488000,pattern(480)); check_byte('h48801f,pattern(511));
        check_byte('h480000,'h56);
        mount(0);
        for (k=0;k<1024;k=k+1)
            if (banked.mem['h480000+k]!==pattern(k)) $fatal(1,"restore offset %0d",k);
        check_byte('h4803ff,pattern(1023));
        store_byte('h480017,'hca);
        wait(sd_wr);
        if (sd_lba!==0 || sd_blk_cnt!==0) $fatal(1,"dirty sector address");
        @(negedge sdram_clk); sd_ack=1;
        for (k=0;k<512;k=k+1) begin
            sd_buff_addr=k;
            @(negedge sdram_clk);
            if (sd_buff_din!==((k==23) ? 8'hca : pattern(k)))
                $fatal(1,"save-back offset %0d",k);
        end
        sd_ack=0;
        $display("PASS sparse typed and raw restore, dirty-sector save-back");

        // Seed scanout independently. The 8bpp line crosses a page boundary.
        for(k=0;k<2048;k=k+1) bitmap.mem[k]=pattern(k);
        blit_src=1; blit_dst='h80000; blit_len=128; blit_start=1;
        fork
            begin
                scan_line(320,320);
                scan_line(160,160);
                scan_line(15,18);
            end
            begin
                repeat (10) begin
                    check_byte(fb(13),pattern(13));
                    check_byte('h1fffff,'h34);
                end
            end
        join
        wait(blit_done);
        for (k=0;k<128;k=k+1)
            if (bitmap.mem['h80000+k]!==pattern(k+1)) $fatal(1,"bad blit byte %0d",k);
        check_byte(fb('h8007f),pattern(128));
        blit_len=0; blit_start=0;
        repeat (8) @(posedge sdram_clk);
        if (blit_done!==0 || dut.mem.remaining!==0) $fatal(1,"empty blit stuck busy");
        if (banked.tsp_fails || bitmap.tsp_fails || banked.thd_fails || bitmap.thd_fails)
            $fatal(1,"QPI setup/hold errors");
        $display("PASS concurrent blit and CPU access, QPI setup and hold");
        $finish;
    end
endmodule
