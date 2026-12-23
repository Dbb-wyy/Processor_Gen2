module serial_tb;
    import soc_map_pkg::*;
    bit clk,rst=1;
    always #1 clk=!clk;
    lite_pkg::apb_t p;
    lite_pkg::apb_rsp_t spi_q,i2c_q;
    wire lite_pkg::apb_rsp_t q=p.addr[15:12]==2 ? spi_q : i2c_q;
    bit freeze,rx_owned,tx_owned,rx_take,tx_valid;
    logic [7:0] tx_data,rx_data;
    logic rx_valid,tx_ready,cs_n,sck,mosi,si,ii,scl_low,sda_low;
    bit slave_low,stretch;
    wire scl_i=!(scl_low || stretch);
    wire sda_i=!(sda_low || slave_low);
    spi_host spi(.miso(!mosi),.q(spi_q),.irq(si),.*);
    i2c_host #(.TIMEOUT(32)) i2c(.q(i2c_q),.irq(ii),.rx_valid(),.tx_ready(),.rx_data(),
        .rx_owned(1'b0),.tx_owned(1'b0),.rx_take(1'b0),.tx_valid(1'b0),.*);
    task automatic access(input logic [31:0] addr,data,input bit write=1,err=0);
        p='{sel:1,enable:0,addr:addr,wdata:data,write:write,strb:15,prot:0};
        @(negedge clk); p.enable=1;
        @(posedge clk);
        assert(q.ready && q.err==err && (write || err || q.rdata==data))
            else $fatal(1,"addr=%h got=%h err=%b expected=%h",addr,q.rdata,q.err,data);
        @(negedge clk); p='0;
    endtask
    int bits;
    logic [7:0] sent;
    always @(posedge sck) begin
        assert(!cs_n); bits++; sent={sent[6:0],mosi};
    end
    task automatic expect_byte(input logic [7:0] val,input bit ack);
        for(int k=7;k>=0;k--) begin
            @(posedge scl_i); assert(sda_i==val[k]) else $fatal(1,"I2C bit %d",k);
            @(negedge scl_i);
        end
        slave_low=ack;
        @(posedge scl_i); assert(sda_i!=ack);
        @(negedge scl_i); slave_low=0;
    endtask
    initial begin
        logic [7:0] reply;
        reply=8'ha6;
        @(negedge sda_i); assert(scl_i);
        @(negedge scl_i); stretch=1;
        fork
            begin repeat(21) @(negedge clk); stretch=0; end
            expect_byte(8'ha0,1);
        join
        @(negedge sda_i); assert(scl_i);
        @(negedge scl_i);
        expect_byte(8'ha1,1);
        for(int k=7;k>=0;k--) begin
            slave_low=!reply[k]; @(posedge scl_i); @(negedge scl_i);
        end
        slave_low=0;
        @(posedge scl_i); assert(sda_i);
        @(negedge scl_i); @(posedge sda_i); assert(scl_i);
        @(negedge sda_i); assert(scl_i);
        @(negedge scl_i); expect_byte(8'hfe,0);
    end
    initial begin
        repeat(3) @(negedge clk); rst=0;
        access(SPI0_DIV_ADDR,1);
        access(SPI0_CTRL_ADDR,3);
        access(SPI0_TX_ADDR,'h35);
        access(SPI0_TX_ADDR,0,1,1);
        access(SPI0_CTRL_ADDR,0,1,1);
        freeze=1;
        wait(si); @(negedge clk);
        assert(bits==8 && sent=='h35 && !sck && !cs_n);
        access(SPI0_RX_ADDR,'hca,0);
        access(SPI0_RX_ADDR,0,0,1);
        access(SPI0_CTRL_ADDR,9);
        rx_owned=1; freeze=0;
        wait(rx_valid); @(negedge clk);
        assert(rx_data==0 && sent==255 && bits==16);
        access(SPI0_RX_ADDR,0,0,1);
        rx_take=1; @(negedge clk); rx_take=0; rx_owned=0;
        access(SPI0_CTRL_ADDR,5);
        tx_owned=1; tx_data=8'h96; tx_valid=1;
        @(negedge clk); tx_valid=0;
        wait(tx_ready); @(negedge clk);
        assert(bits==24 && sent=='h96 && !rx_valid);
        tx_owned=0; access(SPI0_CTRL_ADDR,0);
        assert(cs_n);
        access(I2C0_DIV_ADDR,1,1,1);
        access(I2C0_DIV_ADDR,2);
        access(I2C0_IE_ADDR,1);
        access(I2C0_CMD_ADDR,1,1,1);
        access(I2C0_TX_ADDR,'ha0);
        access(I2C0_CMD_ADDR,1);
        access(I2C0_CMD_ADDR,1,1,1);
        wait(ii); @(negedge clk); access(I2C0_STATUS_ADDR,10,0);
        access(I2C0_TX_ADDR,'ha1);
        access(I2C0_CMD_ADDR,1);
        wait(ii); @(negedge clk); access(I2C0_STATUS_ADDR,10,0);
        access(I2C0_CMD_ADDR,14);
        wait(ii); @(negedge clk);
        access(I2C0_RX_ADDR,'ha6,0);
        access(I2C0_STATUS_ADDR,2,0);
        access(I2C0_TX_ADDR,'hfe);
        access(I2C0_CMD_ADDR,3);
        wait(ii); @(negedge clk);
        access(I2C0_STATUS_ADDR,6,0);
        access(I2C0_STATUS_ADDR,6); assert(!ii);
        stretch=1;
        access(I2C0_TX_ADDR,'hfe);
        access(I2C0_CMD_ADDR,3);
        wait(ii); @(negedge clk);
        access(I2C0_STATUS_ADDR,18,0);
        assert(!scl_low && !sda_low);
        $display("PASS SPI mode 0, CS hold, FF fill, RX discard, I2C repeated START, ACK/NACK, stretch, timeout");
        $finish;
    end
    initial #10000 $fatal(1,"timeout");
endmodule
