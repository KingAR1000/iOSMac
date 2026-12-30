#include "../core/machine.h"
#include "disk.h"

#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>

#define DISK_IO_CHUNK (128u << 20)

int hv_disk_open(HvDisk *d, const char *path, uint64_t offset, int readonly) {
    d->wfd = -1;
    d->fd = open(path, readonly ? O_RDONLY : O_RDWR);
    if (d->fd < 0) return -1;
    struct stat st;
    if (fstat(d->fd, &st) != 0 || (uint64_t)st.st_size < offset) {
        close(d->fd);
        d->fd = -1;
        return -1;
    }
    d->offset = offset;
    d->size = (uint64_t)st.st_size - offset;
    d->readonly = readonly;
    /* HV_WRITE_CACHE=0: writes skip the host's cache (F_NOCACHE), so a long run of them cannot pile up
       gigabytes of dirty pages; reads stay cached, and the kernel keeps the two coherent. Off by default:
       on the Mac bench big writes took 2-3x as long that way (2 GB + sync 4-6 s -> 9-17 s) and everyday
       work was no faster. The phone's installer turns it on for the restore, which writes ~15 GB at once. */
    const char *wc = getenv("HV_WRITE_CACHE");
    if (!readonly && wc && !atoi(wc)) {
        d->wfd = open(path, O_RDWR);
        if (d->wfd >= 0 && fcntl(d->wfd, F_NOCACHE, 1) == -1) {
            close(d->wfd);
            d->wfd = -1;
        }
    }
    return 0;
}

void hv_disk_close(HvDisk *d) {
    if (d->fd >= 0) close(d->fd);
    if (d->wfd >= 0) close(d->wfd);
    d->fd = d->wfd = -1;
}

int hv_disk_read(HvDisk *d, uint64_t off, void *buf, uint64_t len) {
    if (off > d->size || len > d->size - off) return -1;
    uint8_t *p = buf;
    while (len) {
        size_t count = len > DISK_IO_CHUNK ? DISK_IO_CHUNK : (size_t)len;
        ssize_t n = pread(d->fd, p, count, (off_t)(d->offset + off));
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        p += n;
        off += (uint64_t)n;
        len -= (uint64_t)n;
    }
    return 0;
}

/* Giving space back. The guest frees blocks without saying so, so its disk file only grows. While this is on (the
   reclaim script in share.c, which fills the Mac's free space with zeros and deletes them again) blocks of zeros
   become holes in the file instead of being written. Off otherwise: looking for zeros in every write isn't free. */
#define HOLE 4096u
static int64_t reclaim_until; /* CLOCK_MONOTONIC seconds, so a script that is killed doesn't leave it on; 0: off */
static uint64_t reclaimed;

static int64_t seconds(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + 1;
}

void hv_disk_reclaim(int on) { __atomic_store_n(&reclaim_until, on ? seconds() + 2 * 3600 : 0, __ATOMIC_RELAXED); }
uint64_t hv_disk_reclaimed(void) { return __atomic_load_n(&reclaimed, __ATOMIC_RELAXED); }

/* Makes the whole blocks of this write a hole if they are all zeros. 1 if it did, and the write is done. */
static int write_hole(HvDisk *d, uint64_t at, const uint8_t *p, uint64_t len) {
    int64_t until = __atomic_load_n(&reclaim_until, __ATOMIC_RELAXED);
    if (!until || !len || (at | len) % HOLE || p[0] || memcmp(p, p + 1, len - 1) || seconds() > until) return 0;
    fpunchhole_t hole = {.fp_offset = (off_t)at, .fp_length = (off_t)len};
    if (fcntl(d->fd, F_PUNCHHOLE, &hole) == -1) return 0; /* not on this volume: write the zeros */
    __atomic_fetch_add(&reclaimed, len, __ATOMIC_RELAXED);
    return 1;
}

int hv_disk_write(HvDisk *d, uint64_t off, const void *buf, uint64_t len) {
    if (d->readonly || off > d->size || len > d->size - off) return -1;
    const uint8_t *p = buf;
    while (len) {
        size_t count = len > DISK_IO_CHUNK ? DISK_IO_CHUNK : (size_t)len;
        if (write_hole(d, d->offset + off, p, count)) {
            p += count, off += count, len -= count;
            continue;
        }
        ssize_t n = pwrite(d->wfd >= 0 ? d->wfd : d->fd, p, count, (off_t)(d->offset + off));
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return -1;
        p += n;
        off += (uint64_t)n;
        len -= (uint64_t)n;
    }
    return 0;
}

/* HV_FLUSH: 0 fsync; 1 nothing here, what was written is safe in the host's cache as long as the
   host runs; 2 fcntl(F_BARRIERFSYNC). */
int hv_disk_flush(HvDisk *d) {
    if (d->readonly) return 0;
    switch (hv_knob[HV_K_FLUSH]) {
    case 1: return 0;
    case 2: return fcntl(d->fd, F_BARRIERFSYNC) == -1 ? -1 : 0;
    default: return fsync(d->fd);
    }
}
