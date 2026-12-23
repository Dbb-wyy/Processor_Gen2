// Mode 0, one byte of RX buffering. CS is independent of the byte engine.
module spi_host(
    input logic clk,rst,freeze,miso,
    output logic cs_n,sck,mosi,irq,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic rx_owned,tx_owned,rx_take,tx_valid,
    input logic [7:0] tx_data,
    output logic rx_valid,tx_ready,
    output logic [7:0] rx_data
);
    import soc_map_pkg::*;
    logic [3:0] ctrl;
    logic [15:0] div,phase;
    logic [7:0] shift;
    logic [2:0] idx;
    logic busy;
    wire available=!busy && !rx_valid && !freeze;
    wire fill=ctrl[3] && rx_owned && !tx_owned;
    wire cpu_ready=available && !tx_owned && !fill;
    wire transfer=p.sel && p.enable && !q.err;
    wire wr=transfer && p.write;
    wire start_cpu=wr && p.addr==SPI0_TX_ADDR;
    wire cfg=wr && (p.addr==SPI0_CTRL_ADDR || p.addr==SPI0_DIV_ADDR);
    assign cs_n=!ctrl[0];
    assign mosi=busy ? shift[7] : 1'b1;
    assign irq=ctrl[1] && rx_valid;
    assign tx_ready=available && tx_owned;
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(p.addr)
            SPI0_CTRL_ADDR: begin
                q.rdata[3:0]=ctrl;
                if(p.write && (busy || (p.wdata[3] && p.wdata[2]))) q.err=1;
            end
            SPI0_DIV_ADDR: begin q.rdata[15:0]=div; if(p.write && busy) q.err=1; end
            SPI0_TX_ADDR: if(!p.write || !cpu_ready) q.err=1;
            SPI0_RX_ADDR: begin q.rdata[7:0]=rx_data; q.err=p.write || !rx_valid || rx_owned; end
            SPI0_STATUS_ADDR: begin q.rdata[2:0]={busy,rx_valid,cpu_ready}; q.err=p.write; end
            default:q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            ctrl<=0; div<=127; phase<=0; shift<=0; idx<=0; sck<=0;
            busy<=0; rx_valid<=0; rx_data<=0;
        end else begin
            if(wr && p.addr==SPI0_CTRL_ADDR) ctrl<=p.wdata[3:0];
            if(wr && p.addr==SPI0_DIV_ADDR) div<=p.wdata[15:0];
            if((rx_owned && rx_take) || (transfer && p.addr==SPI0_RX_ADDR)) rx_valid<=0;
            if(start_cpu || (available && fill && !cfg) || (tx_ready && tx_valid)) begin
                shift<=start_cpu ? p.wdata[7:0] : fill ? 8'hff : tx_data;
                busy<=1; idx<=7; phase<=div;
            end else if(busy) begin
                if(phase!=0) phase<=phase-1'b1;
                else begin
                    phase<=div; sck<=!sck;
                    if(!sck) rx_data<={rx_data[6:0],miso};
                    else if(idx==0) begin busy<=0; rx_valid<=!ctrl[2]; end
                    else begin idx<=idx-1'b1; shift<={shift[6:0],1'b1}; end
                end
            end
        end
    end
endmodule
