/* The shared folder's WebDAV server (host/share.c), over its socket as the guest reaches it. No machine needed. */
#include "machine.h"
#include "share.h"

#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <time.h>
#include <unistd.h>

int hv_knob[HV_K_COUNT]; /* the engine's settings, which disk.c reads */
static int failures, checks;
#define CHECK(ok, ...) do { checks++; if (!(ok)) { failures++; printf("FAIL %s:%d: ", __FILE__, __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)

static char dir[256], sock_path[100];

static int dial(void) {
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    struct sockaddr_un a = {.sun_family = AF_UNIX};
    memcpy(a.sun_path, sock_path, strlen(sock_path) + 1);
    struct timeval t = {.tv_sec = 5};
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t);
    if (connect(fd, (struct sockaddr *)&a, sizeof a) != 0) { perror("connect"); exit(2); }
    return fd;
}

static char reply[1 << 20];
static size_t reply_len;

/* Sends raw bytes on a new connection and reads until the server closes. Returns the status. */
static int raw(const char *bytes, size_t n) {
    int fd = dial(), status = 0;
    if (send(fd, bytes, n, 0) != (ssize_t)n) { close(fd); return -1; }
    shutdown(fd, SHUT_WR);
    reply_len = 0;
    for (;;) {
        ssize_t r = recv(fd, reply + reply_len, sizeof reply - 1 - reply_len, 0);
        if (r <= 0) break;
        reply_len += (size_t)r;
    }
    reply[reply_len] = 0;
    close(fd);
    sscanf(reply, "HTTP/1.1 %d", &status);
    return status;
}

static int req(const char *method, const char *path, const char *headers, const char *body) {
    char b[8192];
    int n = snprintf(b, sizeof b, "%s %s HTTP/1.1\r\nHost: x\r\nConnection: close\r\n%sContent-Length: %zu\r\n\r\n%s", method, path,
                     headers ? headers : "", body ? strlen(body) : 0, body ? body : "");
    return raw(b, (size_t)n);
}

static const char *body(void) {
    char *p = strstr(reply, "\r\n\r\n");
    return p ? p + 4 : "";
}

static char *at(const char *name) {
    static char p[4][600];
    static int i;
    char *s = p[i++ % 4];
    snprintf(s, sizeof p[0], "%s/%s", dir, name);
    return s;
}
static int exists(const char *name) { struct stat st; return stat(at(name), &st) == 0; }
static void put(const char *name, const char *text) {
    FILE *f = fopen(at(name), "w");
    fputs(text, f);
    fclose(f);
}
static int holds(const char *name, const char *text) {
    char b[256] = {0};
    FILE *f = fopen(at(name), "r");
    if (!f) return 0;
    size_t n = fread(b, 1, sizeof b - 1, f);
    fclose(f);
    return n == strlen(text) && !strcmp(b, text);
}

static double now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (double)t.tv_sec + (double)t.tv_nsec / 1e9;
}

static void basics(void) {
    CHECK(req("PUT", "/a.txt", NULL, "hello") == 201 && holds("a.txt", "hello"), "put a new file");
    CHECK(req("PUT", "/a.txt", NULL, "hello again") == 204 && holds("a.txt", "hello again"), "put over it");
    CHECK(req("GET", "/a.txt", NULL, NULL) == 200 && !strcmp(body(), "hello again"), "get it");
    CHECK(req("MKCOL", "/d", NULL, NULL) == 201 && exists("d"), "make a folder");
    CHECK(req("PUT", "/d/sp%20ace.txt", NULL, "x") == 201 && exists("d/sp ace.txt"), "a name with a space");
    CHECK(req("PROPFIND", "/", "Depth: 1\r\n", NULL) == 207 && strstr(body(), "/a.txt") && strstr(body(), "/d/"), "list the folder");
    CHECK(req("MOVE", "/a.txt", "Destination: http://x/b.txt\r\n", NULL) == 201 && !exists("a.txt") && exists("b.txt"), "move");
    CHECK(req("COPY", "/b.txt", "Destination: /c.txt\r\n", NULL) == 201 && exists("b.txt") && exists("c.txt"), "copy");
    CHECK(req("COPY", "/b.txt", "Destination: /c.txt\r\nOverwrite: F\r\n", NULL) == 412, "copy without overwriting");
    CHECK(req("DELETE", "/c.txt", NULL, NULL) == 204 && !exists("c.txt"), "delete");
    CHECK(req("GET", "/../etc/passwd", NULL, NULL) == 400, "no way out of the folder");
    CHECK(req("GET", "/%2e%2e/etc/passwd", NULL, NULL) == 400, "nor an escaped one");
    CHECK(raw("PUT /ch HTTP/1.1\r\nConnection: close\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n", sizeof "PUT /ch HTTP/1.1\r\nConnection: close\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n2\r\nde\r\n0\r\n\r\n" - 1) == 201
          && holds("ch", "abcde"), "a chunked put");
}

static void ranges(void) {
    put("r", "0123456789");
    CHECK(req("GET", "/r", "Range: bytes=2-4\r\n", NULL) == 206 && !strcmp(body(), "234"), "a range");
    CHECK(req("GET", "/r", "Range: bytes=7-\r\n", NULL) == 206 && !strcmp(body(), "789"), "to the end");
    CHECK(req("GET", "/r", "Range: bytes=-3\r\n", NULL) == 206 && !strcmp(body(), "789"), "the last bytes");
    CHECK(req("GET", "/r", "Range: bytes=20-30\r\n", NULL) == 416, "past the end");
    CHECK(req("GET", "/r", "Range: bytes=5-2\r\n", NULL) == 200 && !strstr(reply, "Content-Length: -"), "backwards is ignored: %.60s", reply);
    CHECK(req("GET", "/r", "Range: bytes=x-y\r\n", NULL) == 200 && !strcmp(body(), "0123456789"), "nonsense is ignored");
    put("empty", "");
    CHECK(req("GET", "/empty", "Range: bytes=0-\r\n", NULL) == 416 || !strstr(reply, "bytes 0--1"), "a range of an empty file");
}

/* Requests that used to delete what they were copying or moving, or the whole folder. */
static void keeps_files(void) {
    put("keep", "k");
    put("src", "s");
    int s = req("COPY", "/src", "Destination: /\r\n", NULL);
    CHECK(s >= 400 && exists("keep") && exists("src"), "copying onto the folder itself must not empty it (%d)", s);
    mkdir(dir, 0755);
    put("keep", "k");
    s = req("DELETE", "//", NULL, NULL);
    CHECK(s >= 400 && exists("keep"), "DELETE // is not a way to delete the folder (%d)", s);
    mkdir(dir, 0755);
    put("keep", "k");
    s = req("DELETE", "/.", NULL, NULL);
    CHECK(s >= 400 && exists("keep"), "nor DELETE /. (%d)", s);
    mkdir(dir, 0755);
    mkdir(at("tree"), 0755);
    put("tree/leaf", "leaf");
    s = req("MOVE", "/tree/leaf", "Destination: /tree\r\n", NULL);
    CHECK(s >= 400 && holds("tree/leaf", "leaf"), "moving a file onto its own folder must not delete it (%d)", s);
    mkdir(at("tree"), 0755);
    put("tree/leaf", "leaf");
    s = req("COPY", "/tree", "Destination: /tree/copy\r\n", NULL);
    CHECK(s >= 400 && !exists("tree/copy"), "a folder can't be copied into itself (%d)", s);
    put("same", "same");
    s = req("COPY", "/same", "Destination: /./same\r\n", NULL);
    CHECK(s >= 400 && holds("same", "same"), "a file copied onto itself under another spelling (%d)", s);
    put("same", "same");
    s = req("MOVE", "/same", "Destination: //same\r\n", NULL);
    CHECK(s >= 400 && holds("same", "same"), "or moved (%d)", s);
}

static void clipboard(void) {
    /* The helper starts by asking for something newer than anything there can be, to learn where the count is. */
    double t0 = now();
    int s = req("GET", "/.iosmac/clipboard?since=9223372036854775807", NULL, NULL);
    CHECK(s == 204 && now() - t0 < 2, "the first question is answered at once, not after 25 s (%d, %.1f s)", s, now() - t0);
    CHECK(strstr(reply, "X-iOSMac-Seq: 0\r\n") && strstr(reply, "X-Henge-Seq: 0\r\n"), "with the count, for both helpers");
    hv_share_set_clipboard("from the phone");
    CHECK(req("GET", "/.iosmac/clipboard?since=0", NULL, NULL) == 200 && !strcmp(body(), "from the phone"), "the device's clipboard");
    CHECK(req("GET", "/.henge/clipboard?since=0", NULL, NULL) == 200, "and for a Mac brought over from Henge");
    CHECK(req("PUT", "/.iosmac/clipboard", NULL, "from the Mac") == 204, "the Mac's");
    char *t = hv_share_take_clipboard();
    CHECK(t && !strcmp(t, "from the Mac"), "reaches the device");
    free(t);
    CHECK(!hv_share_take_clipboard(), "once");
    CHECK(hv_share_agent_seen() >= 0, "the helper was seen");
    CHECK(req("GET", "/.iosmac/install", NULL, NULL) == 200 && strstr(body(), "com.iosmac.agent"), "the set up script");
}

static void odd_requests(void) {
    CHECK(raw("\r\n\r\nGET /r HTTP/1.1\r\nConnection: close\r\n\r\n", sizeof "\r\n\r\nGET /r HTTP/1.1\r\nConnection: close\r\n\r\n" - 1) == 200, "blank lines first");
    CHECK(raw("GARBAGE\r\n\r\n", sizeof "GARBAGE\r\n\r\n" - 1) == 400, "no request line");
    CHECK(req("PUT", "/neg", "Content-Length: -5\r\n", "") >= 200, "a negative length");
    static char big[40000];
    memset(big, 'a', sizeof big);
    memcpy(big, "GET /", 5);
    raw(big, sizeof big); /* no end of head: refused, not a crash */
    CHECK(req("GET", "/r", NULL, NULL) == 200, "and the server goes on");
    /* Two requests in one packet, and a body cut into pieces. */
    CHECK(raw("GET /r HTTP/1.1\r\n\r\nGET /b.txt HTTP/1.1\r\nConnection: close\r\n\r\n", sizeof "GET /r HTTP/1.1\r\n\r\nGET /b.txt HTTP/1.1\r\nConnection: close\r\n\r\n" - 1) == 200 && strstr(reply, "hello again"), "one after the other");
}

/* Many small requests, for the time the framing takes. */
static double speed(void) {
    int fd = dial(), n = 5000;
    static const char r[] = "PROPFIND /r HTTP/1.1\r\nHost: 10.0.2.4\r\nUser-Agent: WebDAVFS/3.0.0 (03008000) Darwin/24.6.0 (arm64)\r\nAccept: */*\r\n"
                            "Content-Type: text/xml\r\nDepth: 0\r\nContent-Length: 0\r\nConnection: keep-alive\r\n\r\n";
    char b[8192];
    double t0 = now();
    for (int i = 0; i < n; i++) {
        if (send(fd, r, sizeof r - 1, 0) != (ssize_t)sizeof r - 1) break;
        size_t have = 0;
        do {
            ssize_t g = recv(fd, b + have, sizeof b - 1 - have, 0);
            if (g <= 0) { close(fd); return -1; }
            have += (size_t)g;
            b[have] = 0;
        } while (!strstr(b, "</D:multistatus>"));
    }
    close(fd);
    return n / (now() - t0);
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    char top[] = "/tmp/iosmac-share-XXXXXX";
    if (!mkdtemp(top)) return 2;
    snprintf(dir, sizeof dir, "%s/Shared", top);
    snprintf(sock_path, sizeof sock_path, "%s/s", top);
    mkdir(dir, 0755);
    if (hv_share_start(dir, sock_path, NULL) != 0) return 2;
    basics();
    ranges();
    odd_requests();
    clipboard();
    printf("%.0f small requests a second\n", speed());
    keeps_files();
    char cmd[400];
    snprintf(cmd, sizeof cmd, "rm -rf '%s'", top);
    if (system(cmd) != 0) return 2;
    printf("%s: %d checks, %d failed\n", failures ? "FAIL" : "ok", checks, failures);
    return failures != 0;
}
