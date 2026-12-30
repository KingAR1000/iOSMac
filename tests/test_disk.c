/* Disk files (host/disk.c): reading, writing, and giving blocks of zeros back. And packed ones (host/hvsparse.c). */
#include "disk.h"
#include "hvsparse.h"
#include "machine.h"

#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

int hv_knob[HV_K_COUNT]; /* core/machine.c's, which needs the whole engine */

static int failures, checks;
#define CHECK(ok, ...) do { checks++; if (!(ok)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)
#define MB (1u << 20)

static char dir[64] = "/tmp/iosmac-disk-XXXXXX";
static char *in(const char *name) {
    static char p[4][128];
    static int i;
    char *s = p[i++ % 4];
    snprintf(s, sizeof p[0], "%s/%s", dir, name);
    return s;
}
static long long used(const char *path) { struct stat st; return stat(path, &st) ? -1 : (long long)st.st_blocks * 512; }
static void blank(const char *path, off_t size) {
    int fd = open(path, O_RDWR | O_CREAT | O_TRUNC, 0600);
    if (fd < 0 || ftruncate(fd, size) != 0) exit(2);
    close(fd);
}
static int same(const char *a, const char *b) {
    FILE *f = fopen(a, "r"), *g = fopen(b, "r");
    static char x[MB], y[MB];
    int ok = f && g;
    while (ok) {
        size_t n = fread(x, 1, sizeof x, f), m = fread(y, 1, sizeof y, g);
        ok = n == m && !memcmp(x, y, n);
        if (n < sizeof x) break;
    }
    if (f) fclose(f);
    if (g) fclose(g);
    return ok;
}

static void reclaim(void) {
    char *path = in("disk");
    blank(path, 64 * MB);
    HvDisk d;
    CHECK(hv_disk_open(&d, path, 0, 0) == 0 && d.size == 64 * MB, "open");
    uint8_t *data = malloc(8 * MB), *zeros = calloc(1, 8 * MB), *back = malloc(8 * MB);
    for (size_t i = 0; i < 8 * MB; i++) data[i] = (uint8_t)(i * 7 + 1);
    CHECK(hv_disk_write(&d, MB, data, 8 * MB) == 0 && hv_disk_flush(&d) == 0, "write");
    long long full = used(path);
    CHECK(full >= 8 * MB, "the data takes space (%lld)", full);

    CHECK(hv_disk_write(&d, MB, zeros, MB) == 0 && hv_disk_reclaimed() == 0, "zeros are written as they are, normally");
    CHECK(used(path) >= full, "and take the space they did");

    hv_disk_reclaim(1);
    CHECK(hv_disk_write(&d, MB, zeros, 4 * MB) == 0, "zeros, giving space back");
    CHECK(hv_disk_reclaimed() == 4 * MB && used(path) <= full - 4 * MB + 65536, "they are holes now (%lld of %lld)", used(path), full);
    CHECK(hv_disk_read(&d, MB, back, 8 * MB) == 0 && !memcmp(back, zeros, 4 * MB) && !memcmp(back + 4 * MB, data + 4 * MB, 4 * MB),
          "which read as zeros, and what is beside them is untouched");
    CHECK(hv_disk_write(&d, 6 * MB + 512, zeros, 4096) == 0 && hv_disk_reclaimed() == 4 * MB, "part of a block is written, not punched");
    CHECK(hv_disk_read(&d, 6 * MB, back, 8192) == 0 && !memcmp(back, data + 5 * MB, 512) && !memcmp(back + 512, zeros, 4096)
          && !memcmp(back + 4608, data + 5 * MB + 4608, 8192 - 4608), "and only that part changes");
    memcpy(back, zeros, 4096);
    back[4095] = 1;
    CHECK(hv_disk_write(&d, 0, back, 4096) == 0 && hv_disk_reclaimed() == 4 * MB, "a last byte that isn't zero");
    uint8_t one = 0;
    CHECK(hv_disk_read(&d, 4095, &one, 1) == 0 && one == 1, "is kept");
    hv_disk_reclaim(0);
    CHECK(hv_disk_write(&d, 7 * MB, zeros, MB) == 0 && hv_disk_reclaimed() == 4 * MB, "off again");
    CHECK(hv_disk_write(&d, 64 * MB - 512, zeros, 1024) == -1 && hv_disk_read(&d, ~0ull, back, 1) == -1, "nothing past the end");
    hv_disk_close(&d);
    free(data), free(zeros), free(back);
}

static void packed(void) {
    char *disk = in("src"), *pack = in("pack"), *out = in("out");
    blank(disk, 40 * MB + 12345);
    int fd = open(disk, O_RDWR);
    /* A byte in every eighth megabyte, inside written (not sparse) zeros, and one at the very end. */
    char *zero = calloc(1, 24 * MB);
    if (pwrite(fd, zero, 24 * MB, 0) != 24 * MB) exit(2);
    for (int i = 0; i < 5; i++)
        if (pwrite(fd, "x", 1, (off_t)i * 8 * MB + 777) != 1) exit(2);
    if (pwrite(fd, "end", 3, 40 * MB + 12342) != 3) exit(2);
    close(fd);
    CHECK(hv_sparse_pack(disk, pack) == 0, "pack");
    struct stat st;
    stat(pack, &st);
    CHECK(st.st_size < 7 * 65536, "only what holds something is packed (%lld bytes)", (long long)st.st_size);
    CHECK(hv_sparse_unpack(pack, out, NULL, NULL) == 0 && same(disk, out), "and it unpacks to the same disk");
    CHECK(hv_sparse_pack(disk, disk) != 0 && same(disk, out), "not onto itself");

    /* Damaged files are refused, and write nothing outside the disk. */
    uint64_t bad[][2] = {{~0ull - 100, 200}, {1000, 1ull << 40}, {41 * MB, 16}, {40 * MB, MB}};
    for (size_t i = 0; i < sizeof bad / sizeof *bad; i++) {
        fd = open(pack, O_RDWR | O_CREAT | O_TRUNC, 0600);
        uint64_t size = 40 * MB;
        if (write(fd, "HVSPARSE", 8) != 8 || write(fd, &size, 8) != 8 || write(fd, bad[i], 16) != 16 || write(fd, zero, 4096) != 4096) exit(2);
        close(fd);
        CHECK(hv_sparse_unpack(pack, out, NULL, NULL) != 0, "damaged record %zu", i);
    }
    CHECK(truncate(pack, 20) == 0 && hv_sparse_unpack(pack, out, NULL, NULL) != 0, "a cut short file");
    free(zero);
}

int main(void) {
    if (!mkdtemp(dir)) return 2;
    reclaim();
    packed();
    char cmd[100];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", dir);
    if (system(cmd) != 0) return 2;
    printf("%s: %d checks, %d failed\n", failures ? "FAIL" : "ok", checks, failures);
    return failures != 0;
}
