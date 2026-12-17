// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// remote_bitbang.cpp: an OpenOCD remote_bitbang server for a Verilator bench (FEAT-086 11d)
//
// OpenOCD's remote_bitbang adapter sends one byte per command over TCP:
//   '0'..'7'  set TCK, TMS, TDI = bits 2, 1, 0 of (c - '0')
//   'R'       read TDO: answer '0' or '1'
//   'r'..'u'  set TRST and SRST = bits 1, 0 of (c - 'r'), 1 = asserted
//   'B', 'b'  the blink LED (ignored)
//   'Q'       quit
// ocd_step() is called by the bench every few core clocks. It never blocks once a client
// is connected: with no byte waiting the core simply runs on.
// ═══════════════════════════════════════════════════════════════════════════════════════
#include <arpa/inet.h>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

static int  s_lfd = -1, s_cfd = -1;
static char s_rbuf[65536];
static int  s_rlen = 0, s_rpos = 0;
static char s_wbuf[65536];
static int  s_wlen = 0;
static int  s_pins = 0x18;      // TCK 0, TMS 0, TDI 0, TRST_N 1 (bit 3), SRST_N 1 (bit 4)

static void flush_out() {
    int off = 0;
    while (off < s_wlen) {
        int n = (int)write(s_cfd, s_wbuf + off, s_wlen - off);
        if (n <= 0) { if (errno == EINTR || errno == EAGAIN) continue; break; }
        off += n;
    }
    s_wlen = 0;
}

extern "C" int ocd_open(int port) {
    s_lfd = socket(AF_INET, SOCK_STREAM, 0);
    int one = 1;
    setsockopt(s_lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    sockaddr_in a{};
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(s_lfd, (sockaddr *)&a, sizeof a) || listen(s_lfd, 1)) {
        perror("[remote_bitbang] bind/listen");
        return -1;
    }
    printf("[remote_bitbang] listening on 127.0.0.1:%d\n", port);
    fflush(stdout);
    s_cfd = accept(s_lfd, nullptr, nullptr);
    if (s_cfd < 0) { perror("[remote_bitbang] accept"); return -1; }
    setsockopt(s_cfd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    fcntl(s_cfd, F_SETFL, O_NONBLOCK);
    printf("[remote_bitbang] OpenOCD connected\n");
    fflush(stdout);
    return 0;
}

// Runs commands until one changes a pin, or none is waiting. Returns the pins
// {SRST_N, TRST_N, TCK, TMS, TDI} in bits 4, 3, 2, 1, 0, with bit 8 set on quit.
extern "C" int ocd_step(int tdo) {
    for (;;) {
        if (s_rpos == s_rlen) {
            if (s_wlen) flush_out();
            int n = (int)read(s_cfd, s_rbuf, sizeof s_rbuf);
            if (n == 0) return s_pins | 0x100;                  // OpenOCD closed the socket
            if (n < 0) {
                if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) return s_pins;
                return s_pins | 0x100;
            }
            s_rlen = n; s_rpos = 0;
        }
        char c = s_rbuf[s_rpos++];
        if (c >= '0' && c <= '7') {
            int v = c - '0';                                     // TCK TMS TDI
            int pins = (s_pins & 0x18) | ((v >> 2) & 1) << 2 | ((v >> 1) & 1) << 1 | (v & 1);
            bool changed = pins != s_pins;
            s_pins = pins;
            if (changed) return s_pins;
        } else if (c == 'R') {
            s_wbuf[s_wlen++] = tdo ? '1' : '0';
            if (s_wlen == (int)sizeof s_wbuf) flush_out();
        } else if (c >= 'r' && c <= 'u') {
            int v = c - 'r';                                     // TRST SRST, 1 = asserted
            s_pins = (s_pins & 0x07) | ((v & 2) ? 0 : 0x08) | ((v & 1) ? 0 : 0x10);
            return s_pins;
        } else if (c == 'Q') {
            if (s_wlen) flush_out();
            return s_pins | 0x100;
        }
    }
}
