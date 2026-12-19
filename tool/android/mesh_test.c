#define MESH_TEST
#include "mesh.c"
#include <assert.h>
#include <stdio.h>

static uint16_t checksum(const uint8_t *p, int size, uint32_t sum) {
    for (int i = 0; i < size; i += 2) sum += word(p+i);
    while (sum >> 16) sum = (sum >> 16) + (sum & 65535);
    return ~sum;
}

static uint16_t transport(const uint8_t *p) {
    uint32_t sum = 0;
    if (p[9] != 1) {
        sum = p[9] + 20;
        for (int i = 12; i < 20; i += 2) sum += word(p+i);
    }
    return checksum(p+20,20,sum);
}

static void frame(uint8_t *p, uint32_t src, uint32_t dst, uint8_t proto) {
    memset(p,0,40);
    p[0]=0x45; p[3]=40; p[8]=64; p[9]=proto;
    put(p+12,src>>16); put(p+14,src);
    put(p+16,dst>>16); put(p+18,dst);
    put(p+10,checksum(p,20,0));
    p[20]=8; p[25]=80;
    put(p+(proto==1 ? 22 : proto==6 ? 36 : 26),transport(p));
}

static void verify(int from, int to, uint32_t src, uint32_t dst,
                   uint32_t expected_src, uint32_t expected_dst, int proto) {
    uint8_t p[40];
    frame(p,src,dst,proto);
    assert(write(from,p,40)==40);
    struct pollfd fd={to,POLLIN,0};
    assert(poll(&fd,1,1000)==1);
    assert(read(to,p,40)==40);
    assert(ip(p+12)==expected_src && ip(p+16)==expected_dst);
    assert(!checksum(p,20,0) && !transport(p));
}

int main(void) {
    int vpn[2], out[3];
    assert(!socketpair(AF_UNIX,SOCK_SEQPACKET|SOCK_NONBLOCK,0,vpn));
    assert(start_bridge(vpn[1],out));
    uint32_t local=0x0a080005, peer=0x0a080006, other=0x0a080007;
    uint32_t addresses[]={local,peer,UINT32_MAX};
    verify(vpn[0],out[0],VPN_IP,peer,VPN_IP,peer,6);
    int changed[2];
    assert(!socketpair(AF_UNIX,SOCK_SEQPACKET|SOCK_NONBLOCK,0,changed));
    assert(publish(out[2],addresses,sizeof(addresses),changed[1]));
    close(changed[1]);
    struct pollfd old={vpn[0],POLLIN,0};
    assert(poll(&old,1,1000)==1 && (old.revents&POLLHUP));
    close(vpn[0]);
    vpn[0]=changed[0];
    usleep(20000);
    for (int i=0;i<3;i++) {
        int proto=(int[]){1,6,17}[i];
        verify(vpn[0],out[1],VPN_IP,peer,local,peer,proto);
        verify(out[1],vpn[0],peer,local,peer,VPN_IP,proto);
        verify(vpn[0],out[0],VPN_IP,other,VPN_IP,other,proto);
        verify(out[0],vpn[0],other,VPN_IP,other,VPN_IP,proto);
    }
    uint8_t packet[40];
    frame(packet,other,local,6);
    assert(write(out[1],packet,40)==40);
    struct pollfd fd={vpn[0],POLLIN,0};
    assert(!poll(&fd,1,30));
    uint32_t subnet[]={local,0x0a080000,0xffffff00};
    assert(publish(out[2],subnet,sizeof(subnet),-1));
    usleep(20000);
    verify(vpn[0],out[1],VPN_IP,other,local,other,17);
    verify(out[1],vpn[0],other,local,other,VPN_IP,17);
    uint32_t clear=0;
    assert(write(out[2],&clear,4)==4);
    usleep(20000);
    verify(vpn[0],out[0],VPN_IP,peer,VPN_IP,peer,6);
    close(out[0]);
    assert(poll(&fd,1,1000)==1 && (fd.revents&POLLHUP));
    close(vpn[0]); close(out[1]); close(out[2]);
    puts("mesh: ICMP/TCP/UDP, checksums, isolation, removal and shutdown passed");
}
