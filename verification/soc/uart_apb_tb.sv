module uart_apb_tb;
    import lite_pkg::*;
    import soc_map_pkg::*;
    bit clk,rst;
    logic tx;
    apb_t p;
    apb_rsp_t q;
    uart_tx #(.CLK_HZ(1600000),.BAUD(100000)) dut(.dma_owned(1'b0),.dma_push(1'b0),.dma_ready(),.dma_data(8'b0),.*);
    task automatic tick;
        #5;clk=1;#5;clk=0;#1;
    endtask
    task automatic write_byte(input byte data,input bit reject);
        p.sel=1; p.enable=0; p.strb=15; p.write=1;
        p.wdata={24'b0,data};p.addr=UART0_TXDATA_ADDR;
        tick();p.enable=1;#1;
        assert(q.ready && q.err==reject);
        tick();p='0;
    endtask
    task automatic read_status(input logic [31:0] expected);
        p.sel=1;p.addr=UART0_STATUS_ADDR;tick();
        p.enable=1;#1;assert(q.ready && !q.err && q.rdata==expected);
        tick();p='0;
    endtask
    initial begin
        rst=1;tick();rst=0;
        read_status(3);
        write_byte(8'ha5,0);
        assert(!tx);
        read_status(0);
        write_byte(8'h00,1);
        repeat(4)tick();
        for(int k=0;k<10;k++) begin
            assert(tx==1'(10'b1101001010>>k));
            repeat(16)tick();
        end
        read_status(3);
        p.sel=1;p.enable=1;p.addr=UART0_TXDATA_ADDR;
        #1;assert(q.err);
        p.addr=UART0_STATUS_ADDR;p.write=1;#1;assert(q.err);
        p.addr=UART0_TXDATA_ADDR;p.strb=1;#1;assert(q.err);
        p.addr=APB_BASE+32'h80;p.strb=15;#1;assert(q.err);
        tick();assert(tx);
        write_byte(8'hff,0);rst=1;tick();assert(tx);
        $display("PASS: UART status, invalid requests, busy rejection, frame integrity, reset");
        $finish;
    end
endmodule
