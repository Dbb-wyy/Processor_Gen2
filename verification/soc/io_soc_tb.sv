module io_soc_tb #(parameter int HZ=50000000, parameter bit DEBUG_EN=0);
    bit clk,external_rst=1,uart_rx_i=1;
    always #1 clk=!clk;
    localparam int DIV=(HZ+57600)/115200;
    logic [31:0] dout,oe;
    logic [3:0] pwm;
    logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low;
    core_types_pkg::trace_t trace;
    bit dmi_valid;
    logic [40:0] dmi_request;
    logic [33:0] dmi_response;
    logic dmi_done;
    int halts;
    io_soc #(.DEBUG_EN(DEBUG_EN),.CLK_HZ(HZ),.ROM_FILE("rv32i/jump/image.mem"),
        .RAM_FILE("rv32imc_zicsr_zifencei/app/image.mem"))
        dut(.flash_in(4'hf),.flash_cs_n(),.flash_sck(),.flash_drive(),.flash_out(),.pins(32'ha5),.miso(!mosi),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    int bits,echoes,overlap,cycles;
    always @(posedge sck) begin
        assert(!cs_n && mosi==1'((bits/8*7+3)>>(7-bits%8)));
        bits++;
    end
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        if(trace.valid && trace.kind==core_types_pkg::DEBUG_ENTRY) halts++;
        else if(trace.valid && trace.kind!=core_types_pkg::RETIRE)
            $fatal(1,"trap pc=%x cause=%x tval=%x",trace.pc,trace.cause,trace.tval);
        if(dout[31] || cycles>500000) $fatal(1,"C error %h pc=%x bits=%d",dout,trace.pc,bits);
        if(!cs_n && dut.ack[0]) overlap++;
    end
    initial begin
        repeat(5) @(negedge clk); external_rst=0;
        wait(dout==1);
        for(int i=0;i<8;i++) begin
            logic [9:0] frame;
            frame={1'b1,8'(65+i),1'b0};
            for(int k=0;k<10;k++) begin
                uart_rx_i=frame[k]; repeat(DIV) @(negedge clk);
            end
        end
        wait(dout==2);
        assert(halts==(DEBUG_EN ? 1 : 0));
        assert(overlap==8 && bits==4096 && echoes==4 && cs_n && oe=='1);
        $display("PASS %0d Hz GCC SoC: UART circular RX x8 during 512-byte SPI DMA, UART TX EFGH, PWM IRQ pending",HZ);
        $finish;
    end
    task automatic control(input logic [31:0] value);
        @(negedge clk); dmi_valid=1; dmi_request={7'h10,value,2'd2};
        @(posedge clk); assert(dmi_done && dmi_response==0);
        @(negedge clk); dmi_valid=0;
    endtask
    if(DEBUG_EN) begin : concurrent_halt
        initial begin
            logic [63:0] stamp;
            wait(dout==1);
            control(1);
            wait(dut.dma.valid);
            control(32'h80000001);
            wait(dut.debug_mode);
            assert(dut.dma_idle);
            stamp=dut.timer.mtime;
            repeat(10000) begin
                @(negedge clk);
                assert(dut.timer.mtime==stamp && !dut.dma.valid && dut.ack==0);
            end
            assert(!sck && !cs_n && dut.receiver.count!=0);
            control(32'h40000001); wait(dut.resume_ack); control(1);
            $display("PASS DMA drain, 10000-cycle debug freeze, UART buffering and resume");
        end
    end
    initial forever begin
        logic [7:0] value;
        @(negedge uart_tx_o);
        repeat(DIV/2) @(negedge clk);
        assert(!uart_tx_o);
        for(int b=0;b<8;b++) begin
            repeat(DIV) @(negedge clk); value[b]=uart_tx_o;
        end
        repeat(DIV) @(negedge clk);
        assert(uart_tx_o && value==8'(69+echoes)); echoes++;
    end
endmodule
