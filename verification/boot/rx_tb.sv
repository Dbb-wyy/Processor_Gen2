module rx_tb;
    import soc_map_pkg::*;
    bit clk,rst=1,rx=1;
    always #1 clk=!clk;
    logic irq;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t q,tx_rsp;
    assign tx_rsp={1'b1,p.addr!=UART0_STATUS_ADDR,32'd3};
    uart_rx #(.CLK_HZ(6400000),.BAUD(100000)) dut(.dma_owned(1'b0),.dma_pop(1'b0),.dma_valid(),.dma_data(),.*);
    task automatic put(input byte d,input int period,input bit bad=0);
        rx=0; repeat(period) @(negedge clk);
        for(int i=0;i<8;i++) begin rx=d[i]; repeat(period) @(negedge clk); end
        rx=!bad; repeat(period) @(negedge clk);
        rx=1;
    endtask
    task automatic apb(input logic [31:0] addr,input bit wr,input int value,input bit err=0);
        p.addr=addr; p.sel=1; p.write=wr; p.strb=wr ? 15 : 0; p.wdata=value;
        @(negedge clk); p.enable=1;
        @(posedge clk);
        assert(q.ready && q.err==err);
        if(!wr && !err) assert(q.rdata==value) else $fatal(1,"got %x expected %x",q.rdata,value);
        @(negedge clk); p='0;
    endtask
    initial begin
        p='0; repeat(4) @(negedge clk); rst=0;
        rx=0; repeat(8) @(negedge clk); rx=1; repeat(70) @(negedge clk);
        apb(UART0_STATUS_ADDR,0,3);
        apb(UART0_RXDATA_ADDR,0,0,1);
        apb(UART0_RXCTRL_ADDR,1,1);
        for(int i=0;i<17;i++) put(8'(i+128),63+i%3);
        assert(irq);
        apb(UART0_STATUS_ADDR,0,23);
        for(int i=0;i<16;i++) apb(UART0_RXDATA_ADDR,0,i+128);
        apb(UART0_STATUS_ADDR,0,19);
        apb(UART0_RXCTRL_ADDR,1,3);
        assert(!irq);
        put(8'h55,64,1);
        repeat(80) @(negedge clk);
        assert(irq);
        apb(UART0_STATUS_ADDR,0,11);
        apb(UART0_RXCTRL_ADDR,1,2);
        put(8'ha5,64);
        assert(!irq);
        apb(UART0_RXDATA_ADDR,0,165);
        apb(UART0_RXDATA_ADDR,1,0,1);
        apb(UART0_STATUS_ADDR,0,3);
        $display("PASS: RX glitch, baud offset, FIFO, IRQ, overflow, framing and recovery");
        $finish;
    end
endmodule
