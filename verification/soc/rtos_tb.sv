module rtos_tb #(parameter int HZ=50000000);
    bit clk,external_rst=1,uart_rx_i=1;
    always #1 clk=!clk;
    localparam int DIV=(HZ+57600)/115200;
    logic [31:0] dout,oe;
    logic [3:0] pwm;
    logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low;
    core_types_pkg::trace_t trace;
    io_soc #(.CLK_HZ(HZ),.ROM_FILE("rv32i/jump/image.mem"),
        .RAM_FILE("rv32imc_zicsr_zifencei/app/image.mem"))
        dut(.dmi_request('0),.dmi_valid(1'b0),.dmi_response(),.dmi_done(),
            .flash_in(4'hf),.flash_cs_n(),.flash_sck(),.flash_drive(),.flash_out(),.pins(32'ha5),.miso(!mosi),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    int cycles,echoes,ticks,ext,calls,low,high;
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        if(trace.valid) case(trace.kind)
            core_types_pkg::EXCEPTION: begin
                assert(trace.cause==11) else $fatal(1,"unexpected trap %h at %h",trace.cause,trace.pc);
                calls++;
            end
            core_types_pkg::INTERRUPT: case(trace.cause)
                32'h80000007: ticks++;
                32'h8000000b: ext++;
                default: $fatal(1,"unexpected IRQ");
            endcase
            default: ;
        endcase
        if(dout[31] || cycles>HZ/12) $fatal(1,"error %h pc=%h ticks=%0d ext=%0d calls=%0d",dout,trace.pc,ticks,ext,calls);
        if(dout[31:28]==1) high=int'(dout[15:0]);
        if(dout[31:28]==2) low=int'(dout[15:0]);
    end
    initial begin
        repeat(5) @(negedge clk); external_rst=0;
        for(int k=0;k<16;k++) begin
            logic [9:0] frame;
            wait(dout==k+1);
            frame={1'b1,8'(65+k),1'b0};
            for(int b=0;b<10;b++) begin
                uart_rx_i=frame[b]; repeat(DIV) @(negedge clk);
            end
        end
        wait(dout==32'h30000000);
        assert(ext==16 && echoes==16 && ticks>=32 && calls>=32);
        assert(low>0 && low<512 && high>0 && high<512);
        $display("PASS FreeRTOS %0d Hz, cycles=%0d ticks=%0d ECALL=%0d UART ISR/queue=%0d, minimum free stack bytes rx=%0d worker=%0d",HZ,cycles,ticks,calls,ext,high*4,low*4);
        $finish;
    end
    initial forever begin
        logic [7:0] value;
        @(negedge uart_tx_o);
        repeat(DIV/2) @(negedge clk); assert(!uart_tx_o);
        for(int b=0;b<8;b++) begin
            repeat(DIV) @(negedge clk); value[b]=uart_tx_o;
        end
        repeat(DIV) @(negedge clk);
        assert(uart_tx_o && value==8'(65+echoes)); echoes++;
    end
endmodule
