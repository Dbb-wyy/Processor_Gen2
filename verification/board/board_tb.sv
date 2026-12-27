`timescale 1ns/1ps
module board_tb #(parameter bit DEBUG_EN=1);
    bit sys_clk,sys_rst_n,uart_rxd=1;
    always #10 sys_clk=!sys_clk;
    tri1 iic_scl,iic_sda;
    tri1 [3:0] flash_dq;
    wire [3:0] pwm_pin;
    wire [1:0] led;
    wire uart_txd,sd_clk,sd_cs,sd_mosi,flash_cs_n;
    davinci_soc #(.DEBUG_EN(DEBUG_EN)) dut(.key(2'b11),.sd_cd(1'b1),.sd_miso(1'b1),.*);
    integer edges=0,boots=0,flash_reads=0;
    // The standard ROM checks the four application header words after SD fails.
    always @(negedge flash_cs_n) if(dut.external_rst===0) flash_reads++;
    always @(posedge dut.clk) if(dut.external_rst===0) begin
        if($isunknown({dut.soc.core.xv,dut.soc.core.mv,dut.soc.core.wv,dut.soc.core.issue}))
            $fatal(1,"unknown pipeline control pc=%x",dut.soc.core.ipc);
        if(dut.soc.core.xv && dut.soc.core.x.kind==rv32i_pkg::BRANCH &&
           $isunknown({dut.soc.core.a,dut.soc.core.b,dut.soc.core.change}))
            $fatal(1,"unknown branch operand pc=%x",dut.soc.core.xpc);
    end
    always @(posedge sd_clk) if(!dut.external_rst) edges++;
    always @(posedge dut.clk) if(dut.external_rst===0) begin
        if(dut.locked!==1 || (!DEBUG_EN && flash_cs_n!==1) || $isunknown(flash_cs_n) || iic_scl!==1 || iic_sda!==1)
            $fatal(1,"clock or peripheral idle");
        if(dut.soc.trace.valid && dut.soc.trace.kind!=core_types_pkg::RETIRE)
            $fatal(1,"trap %x",dut.soc.trace.pc);
    end
    task automatic boot;
        realtime start;
        integer base,previous_reads;
        previous_reads=flash_reads;
        base=edges;
        sys_rst_n=1;
        wait(dut.locked===1);
        if(dut.external_rst!==1) $fatal(1,"early release");
        repeat(3) @(posedge dut.clk);
        if(dut.soc.external_rst!==1) $fatal(1,"missing synchronous reset");
        wait(dut.external_rst===0);
        @(posedge dut.clk); start=$realtime;
        repeat(100) @(posedge dut.clk);
        if($realtime-start!=1000.0) $fatal(1,"MMCM frequency");
        wait(dut.soc.p.sel && dut.soc.p.enable && dut.soc.p.write &&
            dut.soc.p.addr==soc_map_pkg::UART0_RXCTRL_ADDR);
        if(edges-base<80 || sd_cs!==1 || pwm_pin!==4'bzzzz) $fatal(1,"SD init or PWM idle");
        if(flash_reads-previous_reads!=(DEBUG_EN ? 4 : 0) || flash_cs_n!==1)
            $fatal(1,"wrong flash fallback count %d",flash_reads-previous_reads);
        boots++;
    endtask
    task automatic send_byte(input byte value);
        uart_rxd=0; #8680;
        for(int i=0;i<8;i++) begin uart_rxd=value[i]; #8680; end
        uart_rxd=1; #8680;
    endtask
    task automatic receive_byte(input byte expected);
        byte value;
        @(negedge uart_txd); #4340;
        for(int i=0;i<8;i++) begin #8680; value[i]=uart_txd; end
        #8680;
        if(value!=expected || uart_txd!==1) $fatal(1,"UART response %h wanted %h",value,expected);
    endtask
    logic [40:0] drive_dmi;
    task automatic dmi_write(input logic [6:0] address,input int value);
        @(negedge dut.clk);
        drive_dmi={address,value,2'd2};
        force dut.dmi_request=drive_dmi;
        force dut.dmi_valid=1'b1;
        @(posedge dut.clk);
        if(!dut.dmi_done || dut.dmi_response[1:0]!=0) $fatal(1,"DMI write failed");
        @(negedge dut.clk);
        release dut.dmi_valid;
        release dut.dmi_request;
    endtask
    localparam logic [111:0] UART_NOTICE={"G2R1 uart OK",8'h0d,8'h0a};
    task automatic force_uart_boot;
        integer sd_base,flash_base;
        sd_base=edges; flash_base=flash_reads;
        dmi_write('h10,1); dmi_write('h71,4);
        dmi_write('h10,3); dmi_write('h10,1);
        for(int i=$bits(UART_NOTICE)-1;i>=7;i-=8) receive_byte(UART_NOTICE[i-:8]);
        fork
            begin send_byte("G");send_byte("2");send_byte("U");send_byte("1");end
            receive_byte("H");
        join
        if(edges!=sd_base || flash_reads!=flash_base || dut.soc.boot_mode!=0)
            $fatal(1,"UART override accessed media or was not consumed");
        $display("PASS board G2R1 UART override skips SD and Flash");
    endtask
    initial begin
        #400; boot();
        fork
            begin send_byte("G");send_byte("2");send_byte("U");send_byte("1");end
            receive_byte("H");
        join
        #4000; sys_rst_n=0;
        #500;
        if(dut.locked!==0 || dut.external_rst!==1) $fatal(1,"reset assertion");
        boot();
        if(DEBUG_EN) force_uart_boot();
        // Isolate pad timing from timer programming, covered by the APB TB.
        @(negedge dut.clk);
        force dut.oe=32'h00000f03;
        force dut.pwm=4'ha;
        force dut.dout=32'h1;
        #1;
        if(pwm_pin!==4'bzzzz) $fatal(1,"combinational PWM");
        @(negedge dut.clk);
        if(pwm_pin!==4'ha || led!==1) $fatal(1,"registered pads");
        force dut.oe=32'h00000500;
        force dut.pwm=4'h5;
        @(negedge dut.clk);
        if(pwm_pin!==4'bz1z1 || led!==0) $fatal(1,"pad enables");
        release dut.pwm;
        release dut.oe;
        release dut.dout;
        $display("PASS board 50 to 100 MHz, MMCM lock/reset/relock, SD clocks=%0d, UART G2U1 -> H, boots=%0d",edges,boots);
        $finish;
    end
    initial #6000000 $fatal(1,"timeout lock=%b reset=%b pc=%x",dut.locked,dut.external_rst,dut.soc.core.ipc);
endmodule
