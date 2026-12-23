module flash_tb;
    bit clk,external_rst=1,uart_rx_i=1;
    always #1 clk=!clk;
    logic [31:0] dout,oe;
    logic [3:0] pwm,flash_in;
    logic uart_tx_o,cs_n,sck,mosi,scl_low,sda_low;
    logic flash_cs_n,flash_sck,flash_drive,flash_out;
    core_types_pkg::trace_t trace;
    io_soc #(.ROM_FILE("rv32imc_zicsr_zifencei/boot/image.mem"))
        dut(.dmi_request('0),.dmi_valid(1'b0),.dmi_response(),.dmi_done(),
            .pins(0),.miso(1'b1),.scl_i(!scl_low),.sda_i(!sda_low),.*);
    byte unsigned rom[2048];
    int count,words,size,cycles;
    logic [31:0] header;
    bit quad,bad,launched;
    always @(posedge flash_sck) begin
        assert(!flash_cs_n && flash_drive==(count<32));
        if(count<32) header={header[30:0],flash_out};
        count++;
        if(count==32) begin
            assert(header[31:24]==(quad ? 8'h6b : 8'h03));
            assert(32'(header[23:0])==32'h400000+words*4);
        end
    end
    always @(posedge flash_cs_n) if(!external_rst) begin
        assert(count==(quad ? 48 : 64));
        words++; count=0;
    end
    always_comb begin
        flash_in=15;
        if(quad && count>=40) flash_in=4'(rom[words*4+(count-40)/2]>>(count[0] ? 0 : 4));
        if(!quad && count>=32) flash_in[1]=rom[words*4+(count-32)/8][7-count%8];
    end
    always @(posedge clk) if(!external_rst) begin
        cycles++;
        if(trace.valid) begin
            assert(trace.kind==core_types_pkg::RETIRE);
            if(trace.pc>=soc_map_pkg::MAIN_RAM_BASE) launched=1;
        end
        if(cycles>600000) $fatal(1,"timeout %x",trace.pc);
    end
    initial begin
        string msg;
        int fd;
        msg="GEN2 RV32I C PASS 43\r\n";
        quad=$test$plusargs("quad"); bad=$test$plusargs("bad");
        fd=$fopen("flash.bin","rb"); assert(fd!=0);
        size=$fread(rom,fd); $fclose(fd);
        if(bad) rom[16]^=1;
        repeat(5) @(negedge clk); external_rst=0;
        if(bad) begin
            wait(words==(size+3)/4);
            repeat(50000) @(negedge clk);
            assert(!launched && uart_tx_o);
        end else begin
            for(int k=0;k<msg.len();k++) begin
                @(negedge uart_tx_o); repeat(217) @(negedge clk);
                for(int b=0;b<8;b++) begin
                    repeat(434) @(negedge clk); assert(uart_tx_o==msg[k][b]);
                end
                repeat(434) @(negedge clk); assert(uart_tx_o);
            end
            assert(launched && words==(size+3)/4);
        end
        $display("PASS read-only Flash G2U1 boot quad=%b corrupt=%b words=%d",quad,bad,words);
        $finish;
    end
endmodule
