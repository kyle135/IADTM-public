"""Cycle-accurate model of sha256_hmac (engine) with a pluggable compression core.

CORE='comb'  : today's RTL, one-cycle compression (sha256_compress combinational).
CORE='iter'  : HW-022 design, start/busy/done core, one round per clock.

Mirrors the RTL register by register: every cycle the outputs are computed from the
registers, then all registers update together at the edge. Checked against hashlib
and hmac, and the latency against the bench's formula.
"""
import hashlib, hmac, random, struct, sys

M32 = 0xFFFFFFFF
K = [0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,
     0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
     0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,
     0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
     0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,
     0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
     0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,
     0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2]
IV = [0x6a09e667,0xbb67ae85,0x3c6ef372,0xa54ff53a,0x510e527f,0x9b05688c,0x1f83d9ab,0x5be0cd19]

def ror(x, n): return ((x >> n) | (x << (32 - n))) & M32
def S0(a): return ror(a,2) ^ ror(a,13) ^ ror(a,22)
def S1(e): return ror(e,6) ^ ror(e,11) ^ ror(e,25)
def s0(x): return ror(x,7) ^ ror(x,18) ^ (x >> 3)
def s1(x): return ror(x,17) ^ ror(x,19) ^ (x >> 10)
def ch(e,f,g): return (e & f) ^ (~e & g & M32)
def maj(a,b,c): return (a & b) ^ (a & c) ^ (b & c)

def compress_comb(h, blk):
    """sha256_compress (unrolled) + sha256_hmac_w: 64 rounds, then h + result."""
    W = list(blk)
    for t in range(16, 64):
        W.append((s1(W[t-2]) + W[t-7] + s0(W[t-15]) + W[t-16]) & M32)
    a,b,c,d,e,f,g,hh = h
    for t in range(64):
        t1 = (hh + S1(e) + ch(e,f,g) + K[t] + W[t]) & M32
        t2 = (S0(a) + maj(a,b,c)) & M32
        a,b,c,d,e,f,g,hh = (t1+t2)&M32, a, b, c, (d+t1)&M32, e, f, g
    return [(x+y)&M32 for x,y in zip(h,[a,b,c,d,e,f,g,hh])]

class IterCore:
    """Planned sha256_compress: registers r_busy, r_done, r_round, r_hin[8], r_s[8], r_w[16]."""
    R = 64
    def __init__(s): s.reset()
    def reset(s):
        s.busy=0; s.done=0; s.round=0; s.hin=[0]*8; s.st=[0]*8; s.w=[0]*16
    def outputs(s):
        return dict(busy=s.busy, done=s.done, h=[(x+y)&M32 for x,y in zip(s.hin, s.st)])
    def edge(s, start, h, blk):
        nb, nd, nr, nh, ns, nw = s.busy, 0, s.round, s.hin, s.st, s.w
        if s.busy:
            a,b,c,d,e,f,g,hh = s.st
            t1 = (hh + S1(e) + ch(e,f,g) + K[s.round] + s.w[0]) & M32
            t2 = (S0(a) + maj(a,b,c)) & M32
            ns = [(t1+t2)&M32, a, b, c, (d+t1)&M32, e, f, g]
            new = (s1(s.w[14]) + s.w[9] + s0(s.w[1]) + s.w[0]) & M32
            nw = s.w[1:] + [new]
            nr = (s.round + 1) % s.R
            if s.round == s.R - 1:
                nb, nd = 0, 1
        elif start:
            nh, ns, nw, nr, nb = list(h), list(h), list(blk), 0, 1
        s.busy, s.done, s.round, s.hin, s.st, s.w = nb, nd, nr, nh, ns, nw

S_KEY_IPAD, S_KEY_OPAD, S_IDLE, S_ABSORB, S_FULL, S_PAD = range(6)
COMPRESS = (S_KEY_IPAD, S_KEY_OPAD, S_FULL, S_PAD)

class Engine:
    def __init__(s, core):
        s.core_kind = core
        s.core = IterCore() if core == 'iter' else None
        s.reset()
    def reset(s):
        s.state=S_KEY_IPAD; s.key=0; s.hmac=0; s.outer=0; s.blk=[0]*16; s.widx=0
        s.placed=0; s.len=0; s.h=list(IV); s.ipad=[0]*8; s.opad=[0]*8
        s.digest=[0]*8; s.dvalid=0
        if s.core: s.core.reset()

    def step(s, kin, min_):
        """One clock. kin/min_ = (valid, data, last, bytes[, hmac]). Returns (key_ready, msg_ready)."""
        key_ready = (s.state == S_ABSORB) and s.key
        msg_ready = (s.state == S_ABSORB) and not s.key
        v, d, l, by = (kin if s.key else min_)[:4]
        nbytes = by if (l and by < 4) else 4
        mask = {0:0, 1:0xff000000, 2:0xffff0000, 3:0xffffff00}.get(nbytes, M32)
        pad  = {0:0x80000000, 1:0x00800000, 2:0x00008000, 3:0x00000080}.get(nbytes, 0)
        short_key = s.key and l and (s.len + nbytes <= 64)
        skip = short_key and s.len == 64
        word = (d & mask) | (pad if (l and not short_key) else 0)
        blk_wr = ([0]*16 if s.widx == 0 else list(s.blk))
        if s.widx < 16: blk_wr[s.widx] = word
        fits = (s.widx <= 14) if s.placed else (s.widx <= 13)
        lenbits = (s.len * 8) & ((1 << 64) - 1)
        block = list(s.blk)
        if s.state == S_KEY_IPAD: block = [x ^ 0x36363636 for x in s.blk]
        elif s.state == S_KEY_OPAD: block = [x ^ 0x5c5c5c5c for x in s.blk]
        elif s.state == S_PAD:
            if not s.placed and s.widx != 16: block[s.widx] = 0x80000000
            if fits: block[14] = lenbits >> 32; block[15] = lenbits & M32

        # compression handshake
        if s.core:
            co = s.core.outputs()
            c_done, c_busy, h_out = co['done'], co['busy'], co['h']
            c_start = (s.state in COMPRESS) and not c_busy and not c_done
            act = c_done
        else:
            h_out = compress_comb(s.h, block) if s.state in COMPRESS else None
            c_start = False; act = True

        # ---- edge: next state (mirrors the always_ff)
        n = dict(state=s.state, key=s.key, hmac=s.hmac, outer=s.outer, blk=s.blk, widx=s.widx,
                 placed=s.placed, len=s.len, h=s.h, ipad=s.ipad, opad=s.opad,
                 digest=s.digest, dvalid=0)
        st = s.state
        if st == S_KEY_IPAD:
            if act: n.update(ipad=h_out, state=S_KEY_OPAD)
        elif st == S_KEY_OPAD:
            if act: n.update(opad=h_out, state=S_IDLE)
        elif st == S_IDLE:
            n.update(widx=0, outer=0)
            if kin[0]:   n.update(key=1, hmac=0, len=0, h=list(IV), state=S_ABSORB)
            elif min_[0]:
                hm = min_[4]
                n.update(key=0, hmac=hm, len=64 if hm else 0, h=list(s.ipad) if hm else list(IV), state=S_ABSORB)
        elif st == S_ABSORB:
            if v:
                n['len'] = s.len + nbytes
                if short_key:
                    if not skip: n['blk'] = blk_wr
                    n.update(h=list(IV), state=S_KEY_IPAD)
                else:
                    n.update(blk=blk_wr, widx=s.widx + 1)
                    if l: n.update(placed=int(nbytes != 4), state=S_PAD)
                    elif s.widx == 15: n['state'] = S_FULL
        elif st == S_FULL:
            if act: n.update(h=h_out, widx=0, state=S_ABSORB)
        elif st == S_PAD:
            if act:
                if not fits:
                    n.update(h=h_out, blk=[0]*16, widx=0, placed=int(s.placed or s.widx != 16))
                elif s.key:
                    n.update(blk=list(h_out) + [0]*8, h=list(IV), state=S_KEY_IPAD)
                elif s.hmac and not s.outer:
                    n.update(blk=list(h_out) + [0]*8, widx=8, placed=0, len=96, h=list(s.opad), outer=1)
                else:
                    n.update(digest=h_out, dvalid=1, state=S_IDLE)
        if s.core: s.core.edge(c_start, s.h, block)
        for k_, v_ in n.items(): setattr(s, k_, v_)
        return key_ready, msg_ready

def words_of(data, empty_last):
    """Bench's send(): word list of (data, last, bytes)."""
    ln = len(data); nw = (ln + 3) // 4
    nbeats = nw + (1 if (ln == 0 or (empty_last and ln % 4 == 0)) else 0)
    out = []
    for w in range(nbeats):
        chunk = data[4*w:4*w+4]
        d = int.from_bytes(chunk + bytes(4 - len(chunk)), 'big') if chunk else 0
        last = (w == nbeats - 1)
        out.append((d, last, len(chunk) if last else 4))
    return out

def run(eng, items, max_cycles=5_000_000):
    """items: list of ('key'|'msg', bytes, hmac, empty_last). Streams presented back to back
    with no gaps, as the bench's latency test. Returns [(digest_bytes, latency)]."""
    results = []; cyc = 0
    while eng.state != S_IDLE:              # reset derives the empty key first; the bench idles
        eng.step((0,0,0,0), (0,0,0,0,0)); cyc += 1
    for kind, data, hm, el in items:
        ws = words_of(data, el); i = 0; first = None
        while i < len(ws):
            d, l, b = ws[i]
            if first is None: first = cyc
            kin  = (1, d, l, b) if kind == 'key' else (0, 0, 0, 0)
            min_ = (1, d, l, b, hm) if kind == 'msg' else (0, 0, 0, 0, 0)
            kr, mr = eng.step(kin, min_); cyc += 1
            if (kind == 'key' and kr) or (kind == 'msg' and mr): i += 1
            if cyc > max_cycles: raise RuntimeError('stuck')
        if kind == 'msg':
            while True:
                if eng.dvalid:
                    results.append((b''.join(struct.pack('>I', x) for x in eng.digest), cyc - 1 - first + 1))
                    break
                eng.step((0,0,0,0), (0,0,0,0,0)); cyc += 1
                if cyc > max_cycles: raise RuntimeError('no digest')
        # idle until the engine is back in S_IDLE (key derivation, etc.)
        while eng.state != S_IDLE:
            eng.step((0,0,0,0), (0,0,0,0,0)); cyc += 1
    return results

def formula(ln, hm, el, C):
    """The bench's check_latency with C cycles per compression (C = 1 today)."""
    extra = (ln == 0) or (el and ln % 4 == 0)
    nbeats = (ln + 3)//4 + (1 if extra else 0)
    nb_last = 0 if extra else ln - 4*((ln + 3)//4 - 1)
    wpos = (nbeats - 1) % 16
    fits = (wpos + 1 <= 14) if nb_last < 4 else (wpos + 1 <= 13)
    return 1 + nbeats + C*((nbeats - 1)//16 + (1 if fits else 2) + (1 if hm else 0))

if __name__ == '__main__':
    random.seed(1)
    LAT = [0,1,3,4,8,51,52,53,55,56,57,59,60,61,63,64,65,119,120,128,200]
    for core, C in (('comb', 1), ('iter', 66)):
        eng = Engine(core)
        # derive C for the iterative core from one measurement, then hold every case to it
        bad = 0; n = 0; lat_seen = {}
        key = b''
        cases = []
        for ln in LAT:
            for hm in (0, 1):
                for el in (0, 1):
                    cases.append(('msg', bytes(random.getrandbits(8) for _ in range(ln)), hm, el))
        res = run(eng, cases)
        for (kind, data, hm, el), (dg, lat) in zip(cases, res):
            exp = hmac.new(key, data, hashlib.sha256).digest() if hm else hashlib.sha256(data).digest()
            n += 1
            if dg != exp: bad += 1; print('DIGEST MISMATCH', core, len(data), hm, el)
            lat_seen[(len(data), hm, el)] = lat
        lbad = sum(1 for (ln, hm, el), lat in lat_seen.items() if lat != formula(ln, hm, el, C))
        print(f'{core}: {n} digests, {bad} wrong; C = {C}; latency mismatches vs formula: {lbad}')
        if lbad:
            for (ln, hm, el), lat in sorted(lat_seen.items()):
                if lat != formula(ln, hm, el, C): print('  ', ln, hm, el, lat, formula(ln, hm, el, C))

        # keys of every length class, then HMAC and SHA messages with them; back to back
        eng = Engine(core); items = []; exp = []
        for kl in [0, 1, 4, 20, 55, 63, 64, 65, 100, 131, 200]:
            k = bytes(random.getrandbits(8) for _ in range(kl))
            items.append(('key', k, 0, random.getrandbits(1)))
            for ml in [0, 3, 55, 64, 119, 200]:
                m = bytes(random.getrandbits(8) for _ in range(ml))
                hm = random.getrandbits(1)
                items.append(('msg', m, hm, random.getrandbits(1)))
                exp.append(hmac.new(k, m, hashlib.sha256).digest() if hm else hashlib.sha256(m).digest())
        res = run(eng, items)
        kbad = sum(1 for (dg, _), e in zip(res, exp) if dg != e)
        print(f'{core}: {len(exp)} key/message digests after key loads, {kbad} wrong')
        # NIST long message: one million 'a'
        if core == 'iter' or '--long' in sys.argv:
            eng = Engine(core)
            (dg, lat), = run(eng, [('msg', b'a' * 1_000_000, 0, 0)])
            ok = dg == hashlib.sha256(b'a' * 1_000_000).digest()
            print(f'{core}: one million a: {"ok" if ok else "WRONG"}, {lat} cycles')
