module flash_tb;
    localparam int UART_DIV=434;
    bit clk,external_rst=1,uart_rx_i=1;
    always #1 clk=!clk;
    logic [31:0] dout,oe;
    logic [3:0] pwm,flash_in;
    logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low;
    logic flash_cs_n,flash_sck,flash_drive,flash_out;
    logic [40:0] dmi_request;
    logic [33:0] dmi_response;
    logic dmi_done;
    bit dmi_valid;
    core_types_pkg::trace_t trace;
    io_soc #(.DEBUG_EN(1),.ROM_FILE("rv32imc_zicsr_zifencei/boot/image.mem"))
        dut(.pins(0),.miso(1'b1),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    flash_model flash(.*);
    int cycles;
    bit bad,launched;
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        if(trace.valid) begin
            assert(trace.kind==core_types_pkg::RETIRE);
            if(trace.pc>=soc_map_pkg::MAIN_RAM_BASE) launched=1;
        end
        if(cycles>600000) $fatal(1,"timeout %x",trace.pc);
    end
    task automatic dmi_write(input logic [6:0] address,input int value);
        dmi_request={address,value,2'd2}; dmi_valid=1;
        @(posedge clk);
        assert(dmi_done && dmi_response[1:0]==0);
        @(negedge clk); dmi_valid=0;
        repeat(3) @(negedge clk);
    endtask
    task automatic send_byte(input byte value);
        uart_rx_i=0; repeat(UART_DIV) @(negedge clk);
        for(int i=0;i<8;i++) begin
            uart_rx_i=value[i]; repeat(UART_DIV) @(negedge clk);
        end
        uart_rx_i=1; repeat(UART_DIV) @(negedge clk);
    endtask
    task automatic receive(input string msg);
        for(int k=0;k<msg.len();k++) begin
            @(negedge uart_tx_o); repeat(UART_DIV/2) @(negedge clk);
            for(int b=0;b<8;b++) begin
                repeat(UART_DIV) @(negedge clk); assert(uart_tx_o==msg[k][b]);
            end
            repeat(UART_DIV) @(negedge clk); assert(uart_tx_o);
        end
    endtask
    initial begin
        string msg;
        msg="GEN2 RV32I C PASS 43\r\n";
        bad=$test$plusargs("bad");
        repeat(5) @(negedge clk); external_rst=0;
        if($test$plusargs("override")) begin
            dmi_write('h10,1); dmi_write('h71,3);
            dmi_write('h10,3); dmi_write('h10,1);
            receive(bad ? "G2R1 flash FALLBACK UART\r\n" : "G2R1 flash OK\r\n");
            assert(dut.boot_mode==0);
        end
        if(bad) begin
            wait(flash.words==(flash.size+3)/4);
            repeat(50000) @(negedge clk);
            assert(!launched && uart_tx_o);
            fork
                begin send_byte("G"); send_byte("2"); send_byte("U"); send_byte("1"); end
                receive("H");
            join
            fork
                begin repeat(12) send_byte(8'd0); end
                receive("E");
            join
            assert(!launched);
            $display("PASS corrupt Flash image entered G2U1 loader and returned H/E");
        end else begin
            receive(msg);
            assert(launched && flash.words==(flash.size+3)/4);
        end
        $display("PASS read-only Flash G2U1 boot quad=%b corrupt=%b override=%b words=%d",
                 flash.quad,bad,$test$plusargs("override"),flash.words);
        $finish;
    end
endmodule
