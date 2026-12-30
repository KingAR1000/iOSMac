/* What the portable parts of host/ use from macOS and iOS, for running their tests on Linux (make test-portable).
   Included before everything else (-include); on a Mac it isn't used. */
#ifndef IOSMACVM_TEST_COMPAT_H
#define IOSMACVM_TEST_COMPAT_H
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <ftw.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <unistd.h>

#define st_mtimespec st_mtim
#define st_birthtimespec st_ctim
#define SO_NOSIGPIPE SO_KEEPALIVE /* harmless: the test ignores SIGPIPE */

#define F_BARRIERFSYNC 85
#define F_NOCACHE 48
#define F_PUNCHHOLE 99
typedef struct fpunchhole {
    unsigned int fp_flags, reserved;
    off_t fp_offset, fp_length;
} fpunchhole_t;
/* fcntl with the two commands Linux doesn't have. */
#define fcntl(fd, cmd, ...) compat_fcntl(fd, cmd, ##__VA_ARGS__, 0)
#define compat_fcntl(fd, cmd, arg, ...) \
    ((cmd) == F_PUNCHHOLE ? compat_punch(fd, (const void *)(uintptr_t)(arg)) : (cmd) == F_BARRIERFSYNC ? fsync(fd) : (fcntl)(fd, cmd, arg))
static inline int compat_punch(int fd, const void *arg) {
    const fpunchhole_t *h = arg;
    return fallocate(fd, FALLOC_FL_PUNCH_HOLE | FALLOC_FL_KEEP_SIZE, h->fp_offset, h->fp_length);
}

#define REMOVEFILE_RECURSIVE 1
static int compat_rm(const char *p, const struct stat *s, int t, struct FTW *f) { (void)s, (void)t, (void)f; return remove(p); }
static inline int removefile(const char *path, void *state, int flags) {
    (void)state, (void)flags;
    return nftw(path, compat_rm, 16, FTW_DEPTH | FTW_PHYS);
}

#define COPYFILE_ALL 1
#define COPYFILE_RECURSIVE 2
static inline int copyfile(const char *from, const char *to, void *state, int flags) {
    (void)state, (void)flags;
    pid_t p = fork();
    if (p == 0) {
        execlp("cp", "cp", "-a", "-T", from, to, (char *)NULL);
        _exit(127);
    }
    extern int waitpid(pid_t, int *, int);
    int st = 0;
    return p > 0 && waitpid(p, &st, 0) == p && st == 0 ? 0 : (errno = EACCES, -1);
}
#endif
