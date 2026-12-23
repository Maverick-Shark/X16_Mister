`timescale 1ns/1ps

// Exercise the actual emu write pipeline and VERA's register interface.
// This is a bus-level test. The CPUs, PLLs and unrelated peripherals are
// omitted (-i) and the bench drives the CPU side and the two clocks.
module tb_vera_bus;
    reg cpu_clk=0, pix_clk=0, running=0;
    always #62.5 cpu_clk = !cpu_clk;
    always #20 pix_clk = !pix_clk;
    reg [15:0] address=0;
    reg [7:0] data=0;
    reg reading=1;
    emu dut ();

    task automatic write_reg(input [15:0] a, input [7:0] value);
        begin
            @(negedge cpu_clk);
            address=a; data=value; reading=0;
            #1;
            if (dut.vera_d_drive!==0) $fatal(1,"live CPU write on VERA bus");
            @(negedge cpu_clk);
            address=0; data=~value; reading=1;
            repeat (4) @(negedge cpu_clk);
            if (dut.u_vera.dbg_wraddr_r!==a[4:0] || dut.u_vera.dbg_wrdata_r!==value)
                $fatal(1,"VERA failed to capture %h at %h",value,a);
        end
    endtask
    task automatic read_reg(input [15:0] a, input [7:0] value);
        begin
            @(negedge cpu_clk);
            address=a; reading=1;
            do @(posedge cpu_clk); while (!dut.cpu_rdy);
            if (dut.cpu_di!==value) $fatal(1,"read %h at %h expected %h",dut.cpu_di,a,value);
            @(negedge cpu_clk); address=0;
            repeat (3) @(negedge cpu_clk);
        end
    endtask

    initial begin
        force dut.cpu_clk=cpu_clk;
        force dut.pix_clk=pix_clk;
        force dut.cpu_reset_n=running;
        force dut.cpu_a=address;
        force dut.cpu_do=data;
        force dut.cpu_rwn=reading;
        force dut.cpu_bus_valid=1'b1;
        force dut.mem_ready=1'b1;
        force dut.spi_stall=1'b0;
        repeat (150) @(posedge pix_clk);
        running=1;
        // Walk the 8 MHz/25 MHz relative phases and switch on VGA.
        for (integer n=0;n<16;n=n+1) begin
            write_reg('h9f29,8'h11);
            if (dut.u_vera.dbg_video_mode!==1) $fatal(1,"DC_VIDEO not set");
            write_reg('h9f2a,8'h80+n);
            read_reg('h9f2a,8'h80+n);
            write_reg('h9f29,8'h00);
            if (dut.u_vera.dbg_video_mode!==0) $fatal(1,"DC_VIDEO not cleared");
        end
        $display("PASS VERA DC_VIDEO and scale register transfers");
        $finish;
    end
    initial begin #200000; $fatal(1,"VERA bus timeout"); end
endmodule
