#include <assert.h>
#include <string.h>
int main(void) {
    unsigned char a[9], b[9];
    assert(memset(a, 0x1ff, sizeof a) == a);
    for (int i=0; i<9; i++) assert(a[i]==255);
    for (int i=0; i<9; i++) a[i]=i;
    assert(memcpy(b,a,9)==b && memcmp(a,b,9)==0);
    assert(memmove(b+1,b,8)==b+1 && memcmp(a,b+1,8)==0);
    assert(memmove(b,b+1,8)==b && memcmp(a,b,8)==0);
    b[0]=255;
    assert(memcmp(b,a,1)>0 && memcmp(a,b,1)<0);
    assert(memset(b,0,0)==b && b[0]==255);
    return 0;
}
