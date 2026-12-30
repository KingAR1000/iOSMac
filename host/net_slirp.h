#ifndef IOSMACVM_NET_SLIRP_H
#define IOSMACVM_NET_SLIRP_H

#include "machine.h"
#include "virtio_net.h"

/* Before hv_net_attach: the Unix socket behind the guest's 10.0.2.4:80 (share.c). */
void hv_net_set_share_socket(const char *path);
/* Ports of this device that lead to the guest's, from the next hv_net_attach on: "2222:22,*8080:80" is this device's
   port, then the guest's; "*" opens it to the local network, without it only apps on this device reach it. Entries
   that make no sense are left out. HV_NET_FWD overrides it. */
#define HV_NET_FORWARDS 16
typedef struct HvNetForward {
    uint16_t host_port, guest_port;
    int lan;
} HvNetForward;
void hv_net_set_forwards(const char *spec);
int hv_net_parse_forwards(const char *spec, HvNetForward *out, int max); /* how many */
/* User-mode NAT for the guest's virtio-net (see net_slirp.c). Returns 0 on success. */
int hv_net_attach(HvMachine *m, HvVirtioNet *n);
/* CPUs must be stopped. Joins the network worker before its machine is freed. */
void hv_net_detach(void);
/* CPU thread, from the board's tick: hand frames for the guest to the device. */
void hv_net_poll(void);

extern uint64_t hv_net_tx_frames, hv_net_rx_frames;

#endif
