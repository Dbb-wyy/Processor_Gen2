// Read-only SPI Flash responses for the G2U1 packet at the standard boot slot.
module flash_model(
    input logic external_rst,flash_cs_n,flash_sck,flash_drive,flash_out,
    output logic [3:0] flash_in
);
    byte unsigned rom[2048];
    int count,words,size;
    logic [31:0] header;
    bit quad;

    initial begin
        int fd;
        quad=$test$plusargs("quad");
        fd=$fopen("flash.bin","rb");
        assert(fd!=0) else $fatal(1,"missing simulated Flash image");
        size=$fread(rom,fd);
        assert(size>16 && $fgetc(fd)==-1) else $fatal(1,"invalid simulated Flash image size");
        $fclose(fd);
        if($test$plusargs("bad")) rom[16]^=1;
    end

    always @(posedge flash_sck) begin
        assert(!flash_cs_n && flash_drive==(count<32));
        if(count<32) header={header[30:0],flash_out};
        count++;
        if(count==32) begin
            assert(header[31:24]==(quad ? 8'h6b : 8'h03));
            assert(32'(header[23:0])==32'h400000+words*4);
            assert(words<(size+3)/4) else $fatal(1,"Flash read beyond G2U1 packet");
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
endmodule
