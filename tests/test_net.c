/* The guest's network (host/net_slirp.c) with libslirp, and a guest made of nothing but its frames. */
#include "net_slirp.h"
#include "dns_proxy.h"

#include <arpa/inet.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

static int failures, checks;
#define CHECK(ok, ...) do { checks++; if (!(ok)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

/* The rest of the machine, as far as net_slirp.c asks for it. */
void hv_machine_wake(HvMachine *m) { (void)m; }
void hv_dns_proxy_start(void) {}
void hv_dns_proxy_stop(void) {}
int hv_dns_proxy_take(const uint8_t *f, uint32_t n, HvDnsSend s) { (void)f, (void)n, (void)s; return 0; }
static uint8_t got[64][1600];
static uint32_t got_len[64];
static int ngot, room = 1;
int hv_virtio_net_receive(HvVirtioNet *n, const uint8_t *p, uint32_t len) {
    (void)n;
    if (!room || ngot == 64 || len > 1600) return 0;
    memcpy(got[ngot], p, len);
    got_len[ngot++] = len;
    return 1;
}

static void parse(void) {
    HvNetForward f[HV_NET_FORWARDS];
    CHECK(hv_net_parse_forwards("2222:22,*8080:80", f, 16) == 2 && f[0].host_port == 2222 && f[0].guest_port == 22 && !f[0].lan
          && f[1].host_port == 8080 && f[1].guest_port == 80 && f[1].lan, "two ports");
    CHECK(hv_net_parse_forwards(NULL, f, 16) == 0 && hv_net_parse_forwards("", f, 16) == 0 && hv_net_parse_forwards(" ,, ", f, 16) == 0, "none");
    CHECK(hv_net_parse_forwards("0:22, 70000:1, 5:, x:y, 22, 1:2:3, -5:22, 99999999999:1, 5000:5000", f, 16) == 1 && f[0].host_port == 5000, "nonsense is left out");
    CHECK(hv_net_parse_forwards("5000:1,5000:2", f, 16) == 1 && f[0].guest_port == 1, "a port leads to one place");
    CHECK(hv_net_parse_forwards("1:1,2:2,3:3", f, 2) == 2, "no more than asked for");
}

/* The guest's DHCP lease is what libslirp sends forwarded connections to: it asks for that address by ARP. */
static int asks_for_guest(void) {
    for (int i = 0; i < ngot; i++) {
        const uint8_t *p = got[i];
        static const uint8_t guest[4] = {10, 0, 2, 15};
        if (got_len[i] >= 42 && p[12] == 8 && p[13] == 6 && !memcmp(p + 38, guest, 4)) return 1;
    }
    return 0;
}

static void forward(void) {
    static HvMachine m;
    static HvVirtioNet n;
    char spec[64];
    int port = 20000 + getpid() % 20000;
    snprintf(spec, sizeof spec, "%d:22", port);
    hv_net_set_forwards(spec);
    for (int round = 0; round < 3; round++) { /* a Mac that is started again finds its ports free */
        ngot = 0;
        CHECK(hv_net_attach(&m, &n) == 0, "attach %d", round);
        int fd = socket(AF_INET, SOCK_STREAM, 0);
        struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
        inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
        CHECK(connect(fd, (struct sockaddr *)&a, sizeof a) == 0, "round %d: the port is open", round);
        room = 0;
        usleep(50000);
        hv_net_poll();
        CHECK(ngot == 0, "no buffer posted: the frame waits");
        room = 1;
        for (int i = 0; i < 100 && !asks_for_guest(); i++) usleep(20000), hv_net_poll();
        CHECK(asks_for_guest(), "round %d: the connection is on its way to the guest", round);
        close(fd);
        hv_net_detach();
        CHECK(n.transmit == NULL, "detached");
    }
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in a = {.sin_family = AF_INET, .sin_port = htons((uint16_t)port)};
    inet_pton(AF_INET, "127.0.0.1", &a.sin_addr);
    CHECK(connect(fd, (struct sockaddr *)&a, sizeof a) != 0, "closed with the Mac");
    close(fd);
}

int main(void) {
    parse();
    forward();
    printf("%s: %d checks, %d failed\n", failures ? "FAIL" : "ok", checks, failures);
    return failures != 0;
}
