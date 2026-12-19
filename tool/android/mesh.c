#include <errno.h>
#include <poll.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>
#ifndef MESH_TEST
#include <jni.h>
#endif

#define VPN_IP 0xc6120001u
#define MAX_PEERS 4096
struct route { uint32_t network, mask; };
struct routes { uint32_t local, count; struct route peers[MAX_PEERS]; };
struct bridge { int tun, core, mesh, control; };

static uint16_t word(const uint8_t *p) { return (p[0] << 8) | p[1]; }
static uint32_t ip(const uint8_t *p) { return ((uint32_t)word(p) << 16) | word(p + 2); }
static void put(uint8_t *p, uint16_t value) { p[0] = value >> 8; p[1] = value; }

static int has_peer(const struct routes *r, uint32_t target) {
    if (!r->local || !target) return 0;
    for (unsigned i = 0; i < r->count; i++)
        if ((target & r->peers[i].mask) == r->peers[i].network) return 1;
    return 0;
}

// RFC 1624, including the pseudo-header of the first TCP/UDP fragment.
static void adjust(uint8_t *p, uint32_t before, uint32_t after) {
    uint32_t sum = (uint16_t)~word(p) + (uint16_t)~before + (uint16_t)~(before >> 16)
                   + (uint16_t)after + (after >> 16);
    while (sum >> 16) sum = (sum & 65535) + (sum >> 16);
    put(p, ~sum);
}

static int translate(uint8_t *p, size_t n, int offset, uint32_t before, uint32_t after) {
    size_t h = (p[0] & 15) * 4;
    if (h < 20 || h > n || word(p + 2) != n || ip(p + offset) != before) return 0;
    if (!(word(p + 6) & 0x1fff) && (p[9] == 6 || p[9] == 17)) {
        size_t check = h + (p[9] == 6 ? 16 : 6);
        if (check + 2 > n) return 0;
        if (p[9] == 6 || word(p + check)) {
            adjust(p + check, before, after);
            if (p[9] == 17 && !word(p + check)) put(p + check, 65535);
        }
    }
    adjust(p + 10, before, after);
    put(p + offset, after >> 16);
    put(p + offset + 2, after);
    return 1;
}

union ancillary {
    struct cmsghdr alignment;
    char bytes[CMSG_SPACE(sizeof(int))];
};

static int publish(int control, void *data, size_t bytes, int tun) {
    struct iovec iov = { data, bytes };
    struct msghdr msg = {.msg_iov = &iov, .msg_iovlen = 1};
    union ancillary rights = {0};
    if (tun >= 0) {
        msg.msg_control = rights.bytes;
        msg.msg_controllen = sizeof(rights.bytes);
        struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
        c->cmsg_level = SOL_SOCKET;
        c->cmsg_type = SCM_RIGHTS;
        c->cmsg_len = CMSG_LEN(sizeof(int));
        memcpy(CMSG_DATA(c), &tun, sizeof(int));
    }
    ssize_t n;
    do { n = sendmsg(control, &msg, MSG_NOSIGNAL | MSG_DONTWAIT); } while (n < 0 && errno == EINTR);
    return n == (ssize_t)bytes;
}

static int update(struct pollfd *device, int control, struct routes *routes) {
    union ancillary rights = {0};
    struct iovec iov[] = {{&routes->local, 4}, {routes->peers, sizeof(routes->peers)}};
    struct msghdr msg = {.msg_iov = iov, .msg_iovlen = 2,
                         .msg_control = rights.bytes, .msg_controllen = sizeof(rights.bytes)};
    ssize_t n;
    do { n = recvmsg(control, &msg, MSG_CMSG_CLOEXEC); } while (n < 0 && errno == EINTR);
    if (n < 4 || (n-4) % 8) return 0;
    routes->count = (n-4) / 8;
    struct cmsghdr *c = CMSG_FIRSTHDR(&msg);
    if (c && c->cmsg_level == SOL_SOCKET && c->cmsg_type == SCM_RIGHTS) {
        close(device->fd);
        memcpy(&device->fd, CMSG_DATA(c), sizeof(int));
        device->revents = 0;
    }
    return 1;
}

static void *forward(void *arg) {
    struct bridge b = *(struct bridge *)arg;
    free(arg);
    struct routes routes = {0};
    uint8_t packet[65536];
    struct pollfd fds[] = {{b.control,POLLIN,0},{b.tun,POLLIN,0},{b.core,POLLIN,0},{b.mesh,POLLIN,0}};
    for (;;) {
        if (poll(fds, 4, -1) < 0) {
            if (errno == EINTR) continue;
            break;
        }
        for (int i = 0; i < 4; i++) {
            if (fds[i].revents & (POLLHUP | POLLERR | POLLNVAL)) goto done;
            if (!(fds[i].revents & POLLIN)) continue;
            if (!i) {
                if (!update(&fds[1], b.control, &routes)) goto done;
                b.tun = fds[1].fd;
                continue;
            }
            ssize_t n = read(fds[i].fd, packet, sizeof(packet));
            if (n < 0 && (errno == EAGAIN || errno == EINTR)) continue;
            if (n <= 0) goto done;
            int ipv4 = n >= 20 && packet[0] >> 4 == 4;
            if (i == 1) {
                int target = b.core;
                if (ipv4 && has_peer(&routes, ip(packet + 16))) {
                    if (!translate(packet, n, 12, VPN_IP, routes.local)) continue;
                    target = b.mesh;
                }
                send(target, packet, n, MSG_NOSIGNAL | MSG_DONTWAIT);
            } else {
                if (i == 3 && (!ipv4 || !has_peer(&routes, ip(packet + 12))
                    || !translate(packet, n, 16, routes.local, VPN_IP))) continue;
                ssize_t sent = write(b.tun, packet, n);
                if (sent < 0 && errno != EAGAIN && errno != EINTR && errno != ENOBUFS) goto done;
            }
        }
    }
done:
    for (int i = 0; i < 4; i++) close(fds[i].fd);
    return NULL;
}

static int start_bridge(int tun, int out[3]) {
    int pairs[3][2], count = 0;
    struct bridge *b = malloc(sizeof(*b));
    if (!b) goto fail;
    for (; count < 3; count++) {
        if (socketpair(AF_UNIX, SOCK_SEQPACKET | SOCK_NONBLOCK | SOCK_CLOEXEC, 0, pairs[count])) goto fail;
        out[count] = pairs[count][1];
    }
    *b = (struct bridge){tun, pairs[0][0], pairs[1][0], pairs[2][0]};
    pthread_t worker;
    if (pthread_create(&worker, NULL, forward, b)) goto fail;
    pthread_detach(worker);
    return 1;
fail:
    free(b);
    close(tun);
    while (count) { --count; close(pairs[count][0]); close(pairs[count][1]); }
    return 0;
}

#ifndef MESH_TEST
JNIEXPORT jintArray JNICALL Java_com_easytier_jni_MeshBridge_start(JNIEnv *env, jclass cls, jint tun) {
    (void)cls;
    jintArray result = (*env)->NewIntArray(env, 3);
    if (!result) { close(tun); return NULL; }
    int fds[3];
    if (!start_bridge(tun, fds)) return NULL;
    (*env)->SetIntArrayRegion(env, result, 0, 3, fds);
    return result;
}

JNIEXPORT jboolean JNICALL Java_com_easytier_jni_MeshBridge_routes(JNIEnv *env, jclass cls, jint fd, jintArray data, jint tun) {
    (void)cls;
    jsize count = (*env)->GetArrayLength(env, data);
    if (count < 1 || count > 2 * MAX_PEERS + 1) return JNI_FALSE;
    jint values[2 * MAX_PEERS + 1];
    (*env)->GetIntArrayRegion(env, data, 0, count, values);
    return publish(fd, values, count * sizeof(jint), tun);
}
#endif
