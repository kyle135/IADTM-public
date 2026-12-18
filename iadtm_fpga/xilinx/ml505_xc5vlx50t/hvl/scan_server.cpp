// Author: Kyle D. Gilsdorf
// ═══════════════════════════════════════════════════════════════════════════════════════
// scan_server.cpp: a DR-scan server for a Verilator bench (FEAT-086)
//
// Speaks the line protocol of the board scan servers (host/ejtag_xsdb.tcl, and the
// GX150's quartus_stp mips32_1x4_dbg.tcl) on a TCP port:
//   S <hex>   shift the bits (4 per hex digit, MSB first; bit 0 is shifted first)
//             through the user register; answer "R <hex>", the bits captured
//   Q         quit
// scan_poll() never blocks once a client is connected, so the bench's clocks run on.
// ═══════════════════════════════════════════════════════════════════════════════════════
#include <arpa/inet.h>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <string>
#include <sys/socket.h>
#include <unistd.h>
#include <vector>

static int s_cfd = -1;
static std::string s_in;
static std::vector<int> s_bits_in, s_bits_out;

extern "C" int scan_open(int port) {
    int lfd = socket(AF_INET, SOCK_STREAM, 0), one = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    sockaddr_in a{};
    a.sin_family = AF_INET;
    a.sin_port = htons((uint16_t)port);
    a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(lfd, (sockaddr *)&a, sizeof a) || listen(lfd, 1)) { perror("[scan_server] bind/listen"); return -1; }
    printf("[scan_server] listening on 127.0.0.1:%d\n", port);
    fflush(stdout);
    s_cfd = accept(lfd, nullptr, nullptr);
    close(lfd);
    if (s_cfd < 0) { perror("[scan_server] accept"); return -1; }
    setsockopt(s_cfd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
    fcntl(s_cfd, F_SETFL, O_NONBLOCK);
    printf("[scan_server] client connected\n");
    fflush(stdout);
    return 0;
}

static int hexval(char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

// 0: nothing to do; n > 0: a scan of n bits is ready (scan_bit_in); -1: quit.
extern "C" int scan_poll() {
    for (;;) {
        size_t nl = s_in.find('\n');
        if (nl != std::string::npos) {
            std::string line = s_in.substr(0, nl);
            s_in.erase(0, nl + 1);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line == "Q") return -1;
            if (line.size() > 2 && line[0] == 'S' && line[1] == ' ') {
                std::string hex = line.substr(2);
                int n = (int)hex.size() * 4;
                s_bits_in.assign(n, 0);
                s_bits_out.assign(n, 0);
                for (int d = 0; d < (int)hex.size(); d++) {
                    int v = hexval(hex[hex.size() - 1 - d]);
                    if (v < 0) { dprintf(s_cfd, "ERR bad hex\n"); n = 0; break; }
                    for (int b = 0; b < 4; b++) s_bits_in[4 * d + b] = (v >> b) & 1;
                }
                if (n) return n;
            }
            continue;
        }
        char buf[4096];
        int r = (int)read(s_cfd, buf, sizeof buf);
        if (r == 0) return -1;
        if (r < 0) return (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) ? 0 : -1;
        s_in.append(buf, r);
    }
}

extern "C" int  scan_bit_in(int i) { return s_bits_in[i]; }
extern "C" void scan_bit_out(int i, int b) { s_bits_out[i] = b & 1; }

extern "C" void scan_reply() {
    int n = (int)s_bits_out.size();
    std::string s = "R ";
    for (int d = n / 4 - 1; d >= 0; d--) {
        int v = 0;
        for (int b = 0; b < 4; b++) v |= s_bits_out[4 * d + b] << b;
        s += "0123456789abcdef"[v];
    }
    s += '\n';
    size_t off = 0;
    while (off < s.size()) {
        int w = (int)write(s_cfd, s.data() + off, s.size() - off);
        if (w < 0) { if (errno == EAGAIN || errno == EINTR) continue; return; }
        off += w;
    }
}
