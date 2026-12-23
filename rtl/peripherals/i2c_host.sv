// Single controller, open-drain outputs (1 pulls low). Hold SCL between commands.
module i2c_host #(parameter int TIMEOUT=1000000)(
    input logic clk,rst,scl_i,sda_i,
    output logic scl_low,sda_low,irq,
    input lite_pkg::apb_t p,
    output lite_pkg::apb_rsp_t q,
    input logic rx_owned,tx_owned,rx_take,tx_valid,
    input logic [7:0] tx_data,
    output logic rx_valid,tx_ready,
    output logic [7:0] rx_data
);
    import soc_map_pkg::*;
    typedef enum logic [3:0] {IDLE,PRE,START_HI,START_LO,LOW,SETUP,HIGH,SAMPLE,
                              STOP_LO,STOP_SETUP,STOP_HI,STOP_RELEASE,FINISH} state_t;
    state_t state;
    (* ASYNC_REG="TRUE" *) logic [1:0] scl_sync,sda_sync;
    always_ff @(posedge clk) begin
        scl_sync<={scl_sync[0],scl_i};
        sda_sync<={sda_sync[0],sda_i};
    end
    logic [15:0] div,ticks;
    logic [$clog2(TIMEOUT+1)-1:0] stretch;
    logic [7:0] tx,shift;
    logic [3:0] idx;
    logic read_cmd,last,send_stop,held,done,nack,timeout,ie,tx_full;
    wire busy=state!=IDLE;
    wire wr=p.sel && p.enable && p.write && !q.err;
    wire wait_high=!scl_low && !scl_sync[1] && busy && state!=FINISH;
    assign irq=ie && done;
    assign tx_ready=tx_owned && !tx_full && !busy;
    always_comb begin
        q='{ready:1,err:p.write && p.strb!=15,rdata:0};
        case(p.addr)
            I2C0_DIV_ADDR: begin
                q.rdata[15:0]=div;
                if(p.write && (busy || p.wdata[15:0]<2)) q.err=1;
            end
            I2C0_TX_ADDR: begin q.rdata[7:0]=tx; if(p.write && (busy || tx_owned)) q.err=1; end
            I2C0_RX_ADDR: begin q.rdata[7:0]=rx_data; q.err=p.write || rx_owned || !rx_valid; end
            I2C0_CMD_ADDR: if(!p.write || busy ||
                (p.wdata[4] ? !held :
                ((!held && !p.wdata[0]) || (p.wdata[2] ? rx_valid : !tx_full)))) q.err=1;
            I2C0_STATUS_ADDR: q.rdata[4:0]={timeout,held,nack,done,busy};
            I2C0_IE_ADDR: q.rdata[0]=ie;
            default:q.err=1;
        endcase
    end
    always_ff @(posedge clk) begin
        if(rst) begin
            state<=IDLE; div<=249; ticks<=0; stretch<=0;
            scl_low<=0; sda_low<=0; done<=0; nack<=0; held<=0; timeout<=0; ie<=0;
            tx<=0; tx_full<=0; rx_valid<=0; rx_data<=0;
            read_cmd<=0; last<=0; send_stop<=0; idx<=0; shift<=0;
        end else begin
            if(tx_valid && tx_ready) begin tx<=tx_data; tx_full<=1; end
            if((rx_owned && rx_take) ||
               (p.sel && p.enable && !q.err && p.addr==I2C0_RX_ADDR)) rx_valid<=0;
            if(wr) case(p.addr)
                I2C0_DIV_ADDR: div<=p.wdata[15:0];
                I2C0_TX_ADDR: begin tx<=p.wdata[7:0]; tx_full<=1; end
                I2C0_IE_ADDR: ie<=p.wdata[0];
                I2C0_STATUS_ADDR: begin
                    if(p.wdata[1]) done<=0;
                    if(p.wdata[2]) nack<=0;
                    if(p.wdata[4]) timeout<=0;
                end
                default: ;
            endcase
            if(state==IDLE) begin
                if(wr && p.addr==I2C0_CMD_ADDR) begin
                    done<=0; timeout<=0; nack<=0; ticks<=div; idx<=0;
                    read_cmd<=p.wdata[2]; send_stop<=p.wdata[1]; last<=p.wdata[3];
                    shift<=tx;
                    if(!p.wdata[2] && !p.wdata[4]) tx_full<=0;
                    if(p.wdata[4]) state<=STOP_LO;
                    else if(p.wdata[0]) begin sda_low<=0; state<=PRE; end
                    else state<=LOW;
                end
            end else if(wait_high) begin
                if(int'(stretch)==TIMEOUT-1) begin
                    state<=IDLE; scl_low<=0; sda_low<=0; held<=0;
                    done<=1; timeout<=1; stretch<=0;
                end else stretch<=stretch+1'b1;
            end else begin
                stretch<=0;
                if(ticks!=0) ticks<=ticks-1'b1;
                else begin
                    ticks<=div;
                    case(state)
                        PRE: begin scl_low<=0; state<=START_HI; end
                        START_HI: begin sda_low<=1; held<=1; state<=START_LO; end
                        START_LO: begin scl_low<=1; state<=LOW; end
                        LOW: begin
                            sda_low<=idx==8 ? read_cmd && !last : !read_cmd && !shift[7];
                            state<=SETUP;
                        end
                        SETUP: begin scl_low<=0; state<=HIGH; end
                        HIGH: begin
                            if(idx<8) shift<={shift[6:0],sda_sync[1]};
                            else if(!read_cmd) nack<=sda_sync[1];
                            state<=SAMPLE;
                        end
                        SAMPLE: begin
                            scl_low<=1;
                            if(idx==8) begin
                                if(read_cmd) begin rx_data<=shift; rx_valid<=1; end
                                state<=send_stop ? STOP_LO : FINISH;
                            end else begin idx<=idx+1'b1; state<=LOW; end
                        end
                        STOP_LO: begin sda_low<=1; state<=STOP_SETUP; end
                        STOP_SETUP: begin scl_low<=0; state<=STOP_HI; end
                        STOP_HI: begin sda_low<=0; state<=STOP_RELEASE; end
                        STOP_RELEASE: begin held<=0; state<=FINISH; end
                        FINISH: begin sda_low<=0; done<=1; state<=IDLE; end
                        default: state<=IDLE;
                    endcase
                end
            end
        end
    end
endmodule
