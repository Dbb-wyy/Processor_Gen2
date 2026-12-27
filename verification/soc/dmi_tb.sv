module dmi_tb;
    bit clk,external_rst=1,dmi_valid;
    always #1 clk=!clk;
    logic [40:0] dmi_request;
    logic [33:0] dmi_response;
    logic dmi_done;
    core_types_pkg::trace_t trace;
    io_soc #(.DEBUG_EN(1)) dut(.uart_rx_i(1'b1),.miso(1'b1),.scl_i(1'b1),.sda_i(1'b1),
        .pins('0),.flash_in('1),.flash_cs_n(),.flash_sck(),.flash_drive(),.flash_out(),
        .dout(),.oe(),.pwm(),.uart_tx_o(),.cs_n(),.sck(),.mosi(),.scl_low(),.sda_low(),.*);
    task automatic op(input logic [6:0] addr,input int data,input bit write=1,input int mask=-1);
        dmi_valid=1; dmi_request={addr,data,write ? 2'd2 : 2'd1};
        @(posedge clk);
        assert(dmi_done && dmi_response[1:0]==0);
        if(!write) assert((dmi_response[33:2]&mask)==data)
            else $fatal(1,"DMI %h got %h expected %h mask %h",addr,dmi_response[33:2],data,mask);
        @(negedge clk); dmi_valid=0;
        repeat(5) @(negedge clk);
    endtask
    initial begin
        logic [63:0] stamp;
        dut.bus.mem.rom[0]=32'h0000006f;
        repeat(5) @(negedge clk); external_rst=0;
        op('h10,1); op('h11,'hc0c82,0);
        op('h17,'h221001); op('h16,'h401,0);
        op('h16,'h700);
        op('h10,'h90000001); wait(dut.debug_mode); @(negedge clk);
        op('h11,'h382,0);
        stamp=dut.timer.mtime;
        op('h17,'hff000000); op('h16,'h201,0); op('h16,'h700);
        op('h04,'h12345678); op('h17,'h231001);
        op('h04,0); op('h17,'h221001); op('h04,'h12345678,0);
        op('h38,'h50000); op('h39,'h10000000);
        op('h3c,'h00700113); // addi x2,x0,7
        op('h3c,'h0000006f);
        op('h39,'h10000008,0);
        op('h38,'h140000); op('h39,'h10000000); op('h3c,'h00700113,0);
        op('h38,'h100000); op('h39,'h10000002); op('h3c,'h70,0);
        op('h3c,'h80);
        op('h38,'h120000); op('h39,'h10000002); op('h3c,'h80,0);
        op('h3c,'h0090);
        op('h39,'h10000003); op('h38,'h3000,0,'h7000);
        op('h38,'h147000); op('h39,'h30000000); op('h38,'h2000,0,'h7000);
        op('h38,'h47000);
        op('h04,'h10000000); op('h17,'h2307b1);
        assert(dut.timer.mtime==stamp);
        op('h10,'h40000001); op('h11,'h30c82,0);
        op('h10,1);
        repeat(40) @(negedge clk);
        op('h10,'h80000001); wait(dut.debug_mode); @(negedge clk);
        op('h17,'h221002); op('h04,9,0);
        op('h17,'h2207b1); op('h04,'h10000004,0);
        op('h10,3); op('h11,'hc3082,0);
        op('h10,1); op('h11,'hc0c82,0);
        op('h70,'h47325231,0);
        op('h71,2); op('h71,2,0);
        assert(dut.boot_mode==0);
        op('h10,3); op('h71,0,0); op('h71,4); op('h10,3);
        assert(dut.boot_mode==2 && !dut.sys.bootsel);
        op('h10,1); op('h10,3);
        assert(dut.boot_mode==0); // Subsequent reset supersedes an unconsumed override.
        op('h10,1); op('h71,3); op('h10,0); op('h10,1); op('h71,0,0);
        op('h71,4); op('h71,8); op('h71,0,0);
        op('h71,1); op('h10,3); op('h10,1); op('h71,3);
        external_rst=1;
        repeat(3) @(negedge clk); external_rst=0;
        op('h10,1); op('h71,0,0);
        assert(dut.boot_mode==0);
        $display("PASS DMI boot capability, one-shot reset, invalid mode and reset clearing");
        $display("PASS DMI halt, abstract GPR/DPC, SBA 8/16/32, autoincrement, errors, RAM execution, ndmreset");
        $finish;
    end
    initial #10000 $fatal(1,"timeout");
endmodule
