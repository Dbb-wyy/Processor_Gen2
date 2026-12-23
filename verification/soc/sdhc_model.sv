// SPI SDHC command subset, with retained block data across removal.
module sdhc_model(input logic cs_n,sck,mosi,present,output logic miso);
    byte unsigned sector[512],outbox[$],incoming,reply='1;
    byte unsigned disk[4194304];
    bit fs;
    initial begin
        int fd;
        fs=$test$plusargs("fs");
        if(fs) begin
            fd=$fopen("card.img","rb");
            if(fd==0 || $fread(disk,fd)!=4194304) $fatal(1,"card image");
            $fclose(fd);
        end
    end
    int bitpos,cmdpos,cmd,wpos,writes,reads,clocks;
    bit app,active,writing;
    logic [31:0] arg;
    assign miso=cs_n || !present ? 1'b1 : reply[7-bitpos];
    task automatic accept_byte(input byte unsigned b);
        if(writing) begin
            if(wpos<0) begin
                if(b==254) wpos=0;
                else assert(b==255);
            end else begin
                if(wpos<512) begin
                    if(fs) disk[arg*512+wpos]=b;
                    else begin assert(b==8'(wpos*13+17)); end
                    sector[wpos]=b;
                end
                wpos++;
                if(wpos==514) begin
                    writing=0; writes++;
                    outbox.push_back(5); outbox.push_back(0); outbox.push_back(0);
                end
            end
        end else if(cmdpos==0) begin
            if(b[7:6]==1) begin cmd=int'(b[5:0]); arg=0; cmdpos=1; end
            else assert(b==255);
        end else if(cmdpos<5) begin
            arg={arg[23:0],b}; cmdpos++;
        end else begin
            cmdpos=0;
            case(cmd)
                0: begin
                    assert(clocks>=74 && b=='h95 && arg==0);
                    active=0; app=0; outbox.push_back(1);
                end
                8: begin
                    assert(arg=='h1aa && b=='h87);
                    outbox.push_back(1); outbox.push_back(0); outbox.push_back(0);
                    outbox.push_back(1); outbox.push_back('haa);
                end
                55: begin app=1; outbox.push_back(1); end
                41: begin
                    assert(app && arg=='h40000000); active=1; app=0; outbox.push_back(0);
                end
                58: begin
                    assert(active); outbox.push_back(0); outbox.push_back('hc0);
                    repeat(3) outbox.push_back(0);
                end
                24: begin
                    assert(active && (fs ? arg<8192 : arg==123)); outbox.push_back(0); writing=1; wpos=-1;
                end
                17: begin
                    assert(active && (fs ? arg<8192 : arg==123)); reads++;
                    outbox.push_back(0); outbox.push_back(255); outbox.push_back(254);
                    for(int i=0;i<512;i++) outbox.push_back(fs ? disk[arg*512+i] : sector[i]);
                    repeat(2) outbox.push_back(255);
                end
                default:$fatal(1,"SD command %0d",cmd);
            endcase
        end
    endtask
    always @(posedge sck) begin
        if(cs_n && present) clocks++;
        incoming={incoming[6:0],mosi};
    end
    always @(negedge sck or posedge cs_n or negedge present) begin
        if(cs_n || !present) begin
            bitpos=0; reply='1; cmdpos=0; writing=0; outbox.delete();
            if(!present) begin active=0; clocks=0; app=0; end
        end else if(bitpos==7) begin
            bitpos=0;
            if(outbox.size()==0) accept_byte(incoming);
            else assert(incoming==255);
            if(outbox.size()!=0) reply=outbox.pop_front();
            else reply='1;
        end else bitpos++;
    end
endmodule
