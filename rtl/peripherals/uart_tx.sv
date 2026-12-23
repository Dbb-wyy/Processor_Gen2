// M07, TX only, 8N1. Poll TXE before writing. A busy write errors without
// changing the active frame. TC and TXE are identical until a FIFO is added.
module uart_tx #(parameter int CLK_HZ=50000000, BAUD=115200)(
    input logic clk,rst,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic dma_owned,dma_push,
    input logic [7:0] dma_data,
    output logic dma_ready,
    output logic tx
);
    import soc_map_pkg::*;
    localparam int DIV=(CLK_HZ+BAUD/2)/BAUD;
    localparam int N=$clog2(DIV);
    logic [N-1:0] timer;
    logic [9:0] frame;
    logic [3:0] left;
    wire empty=left==0;
    assign dma_ready=empty;
    wire send=!dma_owned && p.addr==UART0_TXDATA_ADDR && p.write && p.strb==4'hf && empty;
    wire status=p.addr==UART0_STATUS_ADDR && !p.write;
    assign tx=frame[0];
    assign q.ready=1;
    assign q.err=!(send || status);
    assign q.rdata={30'b0,empty,empty};
    always_ff @(posedge clk) begin
        if(rst) begin
            timer<=0; frame<='1; left<=0;
        end else if(dma_owned ? dma_push && empty : p.sel && p.enable && send) begin
            frame<={1'b1,(dma_owned ? dma_data : p.wdata[7:0]),1'b0};
            left<=10;
            timer<=N'(DIV-1);
        end else if(!empty) begin
            if(timer!=0) timer<=timer-1'b1;
            else begin
                timer<=N'(DIV-1);
                frame<={1'b1,frame[9:1]};
                left<=left-1'b1;
            end
        end
    end
endmodule
