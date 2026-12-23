// Asynchronous 8N1 RX with mid-bit sampling and a 16-byte distributed FIFO.
module uart_rx #(parameter int CLK_HZ=50000000,BAUD=115200)(
    input logic clk,rst,rx,
    input lite_pkg::apb_t p,
    input lite_pkg::apb_rsp_t tx_rsp,
    output lite_pkg::apb_rsp_t q,
    input logic dma_owned,dma_pop,
    output logic dma_valid,
    output logic [7:0] dma_data,
    output logic irq
);
    import soc_map_pkg::*;
    localparam int DIV=(CLK_HZ+BAUD/2)/BAUD;
    localparam int W=$clog2(DIV);
    (* ASYNC_REG="TRUE" *) logic [1:0] rx_sync='1;
    always_ff @(posedge clk) rx_sync<={rx_sync[0],rx};
    logic [W-1:0] countdown;
    logic [3:0] phase;
    logic [7:0] sample_data;
    wire sample=rx_sync[1];
    wire stop=phase==10 && countdown==0;
    always_ff @(posedge clk) begin
        if(rst) begin phase<=0; countdown<=0; end
        else if(phase==0) begin
            if(!sample) begin
                phase<=1;
                countdown<=W'(DIV/2-1);
            end
        end else if(countdown!=0) countdown<=countdown-1'b1;
        else begin
            countdown<=W'(DIV-1);
            if((phase==1 && sample) || phase==10) phase<=0;
            else begin
                phase<=phase+1'b1;
                if(phase>=2) sample_data<={sample,sample_data[7:1]};
            end
        end
    end

    (* ram_style="distributed" *) logic [7:0] fifo[0:15];
    logic [3:0] rd,wr;
    logic [4:0] count;
    logic frame_err,overrun,irq_en;
    wire valid=count!=0;
    wire access=p.sel && p.enable;
    assign dma_valid=valid;
    assign dma_data=fifo[rd];
    wire pop=valid && (dma_owned ? dma_pop : access && p.addr==UART0_RXDATA_ADDR && !p.write);
    wire push=stop && sample && (count!=16 || pop);
    wire control=access && p.addr==UART0_RXCTRL_ADDR && p.write && p.strb==15;
    assign irq=irq_en && (valid || frame_err || overrun);
    always_ff @(posedge clk) begin
        if(rst) begin rd<=0; wr<=0; count<=0; frame_err<=0; overrun<=0; irq_en<=0; end
        else begin
            if(control) begin
                irq_en<=p.wdata[0];
                if(p.wdata[1]) begin frame_err<=0; overrun<=0; end
            end
            if(stop && !sample) frame_err<=1;
            if(stop && sample && !push) overrun<=1;
            if(push) begin fifo[wr]<=sample_data; wr<=wr+1'b1; end
            if(pop) rd<=rd+1'b1;
            if(push!=pop) count<=push ? count+1'b1 : count-1'b1;
        end
    end
    always_comb begin
        q=tx_rsp;
        case(p.addr)
            UART0_STATUS_ADDR: q.rdata[4:2]={overrun,frame_err,valid};
            UART0_RXDATA_ADDR: begin
                q.err=p.write || !valid || dma_owned;
                q.rdata={24'b0,fifo[rd]};
            end
            UART0_RXCTRL_ADDR: begin
                q.err=p.write && p.strb!=15;
                q.rdata={31'b0,irq_en};
            end
            default: ;
        endcase
    end
endmodule
