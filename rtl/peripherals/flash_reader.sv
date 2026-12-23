// Read-only SPI NOR, mode 0. IO0 drives the command/address, then releases.
// The external device must already support quad output for 6Bh.
module flash_reader(
    input logic clk,rst,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic [3:0] flash_in,
    output logic flash_cs_n,flash_sck,flash_drive,flash_out
);
    import soc_map_pkg::*;
    logic [31:0] header,shift;
    logic [6:0] index;
    logic [1:0] phase;
    logic busy,quad,valid;
    wire transfer=p.sel && p.enable && !q.err;
    assign flash_cs_n=!busy;
    assign flash_drive=busy && index<32;
    assign flash_out=header[31];
    always_comb begin
        q='{ready:1,err:0,rdata:0};
        case(p.addr)
            QSPI_READ_ADDR: q.err=!p.write || p.strb!=15 || busy || valid ||
                |p.wdata[31:25] || p.wdata[1:0]!=0;
            QSPI_STATUS_ADDR: begin q.rdata[1:0]={valid,busy}; q.err=p.write; end
            QSPI_DATA_ADDR: begin
                q.err=p.write || !valid;
                q.rdata={shift[7:0],shift[15:8],shift[23:16],shift[31:24]};
            end
            default:q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            phase<=0; busy<=0; valid<=0; index<=0; flash_sck<=0;
            quad<=0; header<=0; shift<=0;
        end else begin
            if(transfer && p.addr==QSPI_DATA_ADDR) valid<=0;
            if(transfer && p.addr==QSPI_READ_ADDR) begin
                header<={p.wdata[24] ? 8'h6b : 8'h03,p.wdata[23:0]};
                index<=0; phase<=0; busy<=1; quad<=p.wdata[24];
            end else if(busy) begin
                phase<=phase+1'b1;
                if(phase==3) begin
                    flash_sck<=!flash_sck;
                    if(!flash_sck) begin
                        if(quad && index>=40) shift<={shift[27:0],flash_in};
                        else if(!quad && index>=32) shift<={shift[30:0],flash_in[1]};
                    end else begin
                        if(index<32) header<={header[30:0],1'b0};
                        if(index==(quad ? 47 : 63)) begin busy<=0; valid<=1; end
                        index<=index+1'b1;
                    end
                end
            end
        end
    end
endmodule
