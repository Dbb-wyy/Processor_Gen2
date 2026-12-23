#include "Vsim_tap.h"
#include <cstdio>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <cstring>

int main(int argc, char **argv) {
    sockaddr_un address{};
    address.sun_family=AF_UNIX;
    if (argc!=2 || strlen(argv[1])>=sizeof(address.sun_path)) return 1;
    strcpy(address.sun_path,argv[1]);
    int fd=socket(AF_UNIX,SOCK_STREAM,0);
    if (fd<0 || bind(fd,(sockaddr*)&address,sizeof(address)) || listen(fd,1)) {
        perror("simulation socket"); return 1;
    }
    int conn=accept(fd,nullptr,nullptr);
    if (conn<0) return 1;
    Vsim_tap top;
    auto cycle=[&]() {
        top.clk=1; top.eval(); top.clk=0; top.eval();
    };
    top.external_rst=1;
    for(int i=0;i<8;i++) cycle();
    top.external_rst=0;
    char buf[4096];
    ssize_t n;
    while ((n=read(conn,buf,sizeof buf))>0) {
        for (int i=0;i<n;i++) {
            char c=buf[i];
            if (c>='0' && c<='7') {
                top.tdi=c&1; top.tms=(c>>1)&1; top.tck=(c>>2)&1;
                top.eval();
                cycle(); cycle();
            } else if (c=='R') {
                if (write(conn,top.tdo ? "1" : "0",1)!=1) return 1;
            } else if (c=='Q') return 0;
        }
    }
    return n<0;
}
