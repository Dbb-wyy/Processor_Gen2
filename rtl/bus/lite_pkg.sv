package lite_pkg;
    typedef struct packed {
        logic awvalid,wvalid,bready,arvalid,rready;
        logic [31:0] awaddr,wdata,araddr;
        logic [3:0] wstrb;
        logic [2:0] awprot,arprot;
    } master_t;
    typedef struct packed {
        logic awready,wready,bvalid,arready,rvalid;
        logic [1:0] bresp,rresp;
        logic [31:0] rdata;
    } slave_t;
    typedef struct packed {
        logic sel,enable,write;
        logic [31:0] addr,wdata;
        logic [3:0] strb;
        logic [2:0] prot;
    } apb_t;
    typedef struct packed {
        logic ready,err;
        logic [31:0] rdata;
    } apb_rsp_t;
endpackage
