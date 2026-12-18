package core_types_pkg;
  typedef struct packed {
    logic valid;
    logic [31:0] addr;
  } fetch_req_t;

  typedef struct packed {
    logic valid;
    logic [31:0] addr;
    logic write;
    logic [3:0] be;
    logic [31:0] wdata;
  } data_req_t;

  typedef struct packed {
    logic valid;
    logic err;
    logic [31:0] rdata;
  } rsp_t;

  typedef struct packed {
    logic valid;
    logic write;
    logic [15:0] regno;
    logic [31:0] wdata;
  } debug_req_t;

  typedef enum logic [1:0] {RETIRE, EXCEPTION, INTERRUPT, DEBUG_ENTRY} event_t;
  typedef struct packed {
    logic valid;
    event_t kind;
    logic [31:0] pc, next_pc, insn;
    logic [2:0] insn_bytes;
    logic rd_we;
    logic [4:0] rd;
    logic [31:0] rd_data, cause, tval;
    logic [31:0] mem_addr, mem_rdata, mem_wdata;
    logic [3:0] mem_rmask, mem_wmask;
  } trace_t;
endpackage
