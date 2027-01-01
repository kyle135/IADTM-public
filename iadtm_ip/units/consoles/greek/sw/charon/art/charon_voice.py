#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""What the hospital's loudspeakers say: the words on the screen, and the recordings in art/voice, which are kept because not every
computer can speak.

charon_voice.py <voices> <screams> makes those again. It needs Piper (pip install piper-tts soundfile), two of its voices in the folder
<voices>, both trained from scratch on recordings in the public domain: en_US-ljspeech-high, a woman, and en_US-norman-medium, a man;
and in the folder <screams> two recordings of people, both CC0:
    wilhelm.wav    commons.wikimedia.org, "VOXScrm Man eaten by alligator; screams (Wilhelm CS USC).wav", by Sheb Wooley
    woman.ogg      opengameart.org/node/147410, "Female Scream 1"
"""
import os, sys, wave
import numpy as np
R = 24414; RATE = R // 2                               # While it is worked on; and of the files, which hold 8 bits a sample: it is a cheap loudspeaker
HERE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "voice")
Le, Ly, At, Ke, Ar = "[[lˈiːθi]]", "[[lˈɪsə]]", "[[ˈɑːteɪ]]", "[[kˈɛɹ]]", "[[ˈɑːɹə]]"
# Who says it, how (c: to its end, a number: so many seconds before it somebody screams, r: the tape runs down), what is heard, and what is read
SAID = [("w", "c", "Good morning. The end of the world is running on time.", ("GOOD MORNING. THE END OF THE WORLD", "IS RUNNING ON TIME.")),
        ("m", "c", f"{Le} helps you forget the pain. And the stairs. And your name.", ("LETHE HELPS YOU FORGET THE PAIN.", "AND THE STAIRS. AND YOUR NAME.")),
        ("w", .36, "Visitors are kindly asked not to be eaten in the corridors.", ("VISITORS ARE KINDLY ASKED", "NOT TO BE EATEN IN THE CORRIDORS.")),
        ("w", "c", f"Too forgetful to get out of bed? That is the {Le}. Try {Ly}.", ("TOO FORGETFUL TO GET OUT OF BED?", "THAT IS THE LETHE. TRY LYSSA.")),
        ("m", "c", "The fire outside is not a drill. Drills have been cancelled.", ("THE FIRE OUTSIDE IS NOT A DRILL.", "DRILLS HAVE BEEN CANCELLED.")),
        ("w", "c", f"{Ly} users may bite. This is normal. {At} burns the anger right off.", ("LYSSA USERS MAY BITE. THIS IS NORMAL.", "ATE BURNS THE ANGER RIGHT OFF.")),
        ("m", "c", "The morgue is full. Please wait to be called before dying.", ("THE MORGUE IS FULL. PLEASE WAIT", "TO BE CALLED BEFORE DYING.")),
        ("m", "c", f"On fire? That is the {At}. {Ke} cools you down. For good.", ("ON FIRE? THAT IS THE ATE.", "KER COOLS YOU DOWN. FOR GOOD.")),
        ("m", "c", "Will the owner of the burning city please move it.", ("WILL THE OWNER OF THE BURNING CITY", "PLEASE MOVE IT.")),
        ("m", "c", f"Still walking after {Ke}? {Ar} will keep an eye on you.", ("STILL WALKING AFTER KER?", "ARA WILL KEEP AN EYE ON YOU.")),
        ("m", "c", "The cure has been found. We are working on a cure for it.", ("THE CURE HAS BEEN FOUND.", "WE ARE WORKING ON A CURE FOR IT.")),
        ("w", "c", f"Cannot sleep while {Ar} watches? {Le} helps you forget.", ("CANNOT SLEEP WHILE ARA WATCHES?", "LETHE HELPS YOU FORGET.")),
        ("m", "plea", "", ()),
        ("w", "c", "Our five partners thank each other for another record year.", ("OUR FIVE PARTNERS THANK EACH OTHER", "FOR ANOTHER RECORD YEAR.")),
        ("m", "c", "The end of the world is not covered by your plan.", ("THE END OF THE WORLD", "IS NOT COVERED BY YOUR PLAN.")),
        ("w", "r", "The owners could not be reached, they are above this kind of thing.", ("THE OWNERS COULD NOT BE REACHED.", "THEY ARE ABOVE THIS KIND OF THING.")),
        ("m", .30, "Thank you for your patients, we will take more.", ("THANK YOU FOR YOUR PATIENTS.", "WE WILL TAKE MORE."))]
SCREAM = {2: ("woman.ogg", .62, 1.38, 1), 16: ("wilhelm.wav", 13.85, 14.75, 1)}
# He taps it, asks it whether it is on, and then it all comes out. The last line is the one he is paid for. Seconds of silence; taps; or what he says, how slowly, how much higher, how loud
PLEA = [("tap", .7), .16, ("tap", .9), .14, ("tap", 1), .55, ("Is this on?", 1.15, 1, .6), .5, ("tap", 1), .07, ("tap", 1), .1, ("howl", 1), .25, ("Hello? Is this thing on?", 1.05, 1.02, .75), .45, ("Oh, thank God.", 1.1, 1.03, .7), .3,
        ("Please, if anyone can hear me, they are in the break room!", .92, 1.07, .85), .12, ("They ate the coffee machine! They ate Kevin!", .84, 1.12, .95), .08, ("I have a family! I have a dental plan! Please, please, send somebody!", .76, 1.17, 1), .35, ("tap", .8), .95,
        ("Thank you for choosing [[æsklˈiːpiəs]].", 1.25, .99, .6), .1]
# What is read of that: the line he is at, how far into it, and two lines on the screen, the second one later by a part of the line
PLEADS = [(0, ("IS THIS ON?",)), (1, ("HELLO? IS THIS THING ON?",)), (2, ("OH, THANK GOD.",)), (3, ("PLEASE, IF ANYONE CAN HEAR ME,", "THEY ARE IN THE BREAK ROOM!")), (4, ("THEY ATE THE COFFEE MACHINE!", "THEY ATE KEVIN!")),
          (5, ("I HAVE A FAMILY! A DENTAL PLAN!", "PLEASE, PLEASE, SEND SOMEBODY!")), (6, ("THANK YOU FOR CHOOSING ASCLEPIUS.",))]

def read(i):
    """A recording, and where its lines begin, in seconds: [(at, line), ...]. A line of "" clears the screen."""
    with wave.open(f"{HERE}/{i:02}.wav") as w: assert w.getframerate() == RATE and w.getsampwidth() == 1; x = (np.frombuffer(w.readframes(w.getnframes()), np.uint8) - 128.0) / 127
    with open(f"{HERE}/when.txt") as f: when = [[float(v) for v in l.split()] for l in f][i]
    return x, when
def pages(i): return [q for _, q in PLEADS] if SAID[i][1] == "plea" else [SAID[i][3]]

# ---- Making them ---------------------------------------------------------------------------------------
def main(voices, screams):
    import soundfile
    from piper import PiperVoice, SynthesisConfig
    who = {k: PiperVoice.load(f"{voices}/en_US-{v}.onnx") for k, v in (("w", "ljspeech-high"), ("m", "norman-medium"))}; g = np.random.default_rng(3)
    def low(x, f): X = np.fft.rfft(x); q = np.fft.rfftfreq(len(x), 1 / R); return np.fft.irfft(X / (1 + (q / f) ** 4), len(x))
    def still(s): return np.zeros(int(s * R))
    def speak(k, text, slow, calm=.8, loose=.667):
        q = [c.audio_float_array for c in who[k].synthesize(text, SynthesisConfig(length_scale=slow, noise_scale=loose, noise_w_scale=calm))]; x = np.concatenate(q); r = who[k].config.sample_rate; i = np.flatnonzero(np.abs(x) > .01); x = x[max(0, i[0] - 400):i[-1] + 1500]
        x = np.interp(np.arange(0, len(x) - 1, r / R), np.arange(len(x)), x); return x / np.abs(x).max()
    def tap(k): t = np.arange(int(.16 * R)) / R; return k * (np.sin(2 * np.pi * (190 * t - 260 * t * t)) * np.exp(-38 * t) + .9 * g.standard_normal(len(t)) * np.exp(-170 * t) + .5 * np.sin(2 * np.pi * 720 * t) * np.exp(-60 * t))
    def howl(): t = np.arange(int(1.1 * R)) / R; return .42 * np.sin(2 * np.pi * (1480 * t + 60 * t * t) + .6 * np.sin(2 * np.pi * 7 * t)) * np.minimum(1, (t / .5) ** 2) * np.minimum(1, (1.1 - t) / .12)
    def scream(i):
        """Somebody at the microphone, and then the microphone on the floor."""
        n, a, b, f = SCREAM[i]; x, r = soundfile.read(f"{screams}/{n}"); x = x.mean(1) if x.ndim > 1 else x; x = x[int(a * r):int(b * r)]; X = np.fft.rfft(x); X[int(11000 * len(x) / r):] = 0; x = np.fft.irfft(X, len(x)); x = np.interp(np.arange(0, len(x) - 1, f * r / R), np.arange(len(x)), x)
        x[:60] *= np.linspace(0, 1, 60); x[-1000:] *= np.linspace(1, 0, 1000); n = int(.35 * R); t = np.arange(n) / R; bang = np.sin(2 * np.pi * (300 * t - 250 * t * t)) * np.exp(-28 * t) + .7 * g.standard_normal(n) * np.exp(-60 * t); return np.concatenate([x / np.abs(x).max(), bang, .5 * bang])
    def tape(x, f):
        at, p = [], 0.0
        while p < len(x) - 1: at.append(p); p += f(len(at) / R)
        return np.interp(at, np.arange(len(x)), x)
    def speaker(x):
        """Cheap, too loud, and in a long corridor."""
        x = np.concatenate([x, still(1.2)]); N = len(x); f = np.fft.rfftfreq(N, 1 / R); x = np.fft.irfft(np.fft.rfft(x) * 10 ** (np.interp(f, (0, 250, 480, 900, 1900, 3000, 3700, 5200, 12300), (-60, -40, -6, 0, 5, 3, -6, -40, -80)) / 20), N); x = np.tanh(2.6 * x / np.abs(x).max())
        n = int(1.2 * R); t = np.arange(n) / R; h = low(np.random.default_rng(5).standard_normal(n) * np.exp(-4.6 * t) * np.minimum(1, t / .03), 2600); h /= np.sqrt(np.sum(h * h)); wet = np.fft.irfft(np.fft.rfft(x, N + n) * np.fft.rfft(h, N + n), N + n)[:N]
        x = x + .37 * wet + .005 * g.standard_normal(N); x[-3000:] *= np.linspace(1, 0, 3000); return x / np.abs(x).max()
    os.makedirs(HERE, exist_ok=True); when = []
    for i, (k, how, text, lines) in enumerate(SAID):
        if how == "plea":
            x, at = [], []
            for q in PLEA:
                n = sum(map(len, x)) / R
                if isinstance(q, float): x.append(still(q))
                elif q[0] in ("tap", "howl"): x.append(tap(q[1]) if q[0] == "tap" else howl())
                else: y = speak(k, q[0], q[1], 1.0, .9); x.append(q[3] * np.interp(np.arange(0, len(y) - 1, q[2]), np.arange(len(y)), y)); at.append((n, len(x[-1]) / R))
            x = np.concatenate(x); marks = [v for (n, _), (t, s) in zip(PLEADS, at) for v in (t, t + .55 * s)]
        else:
            last = how == "r" or i == len(SAID) - 1; x = speak(k, text, 1.3 if last else 1.12, .5 if last else .8); T = len(x) / R
            marks = [0, T * len(lines[0]) / (len(lines[0]) + len(lines[1]))]
            if not isinstance(how, str): x = x[:len(x) - int(how * R)]; x[-120:] *= np.linspace(1, 0, 120); x = np.concatenate([x, scream(i)])
            x = tape(x, (lambda t: max(.2, 1 - .55 * max(0, min(1, (t - .5 * T) / (.62 * T))) ** 1.3)) if how == "r" else lambda t: 1 + .006 * np.sin(2 * np.pi * .7 * t))
        x = speaker(x); X = np.fft.rfft(x); X[int(5600 * len(x) / R):] = 0; x = np.fft.irfft(X, len(x))[::2]; x = x / np.abs(x).max()
        with wave.open(f"{HERE}/{i:02}.wav", "wb") as w: w.setnchannels(1); w.setsampwidth(1); w.setframerate(RATE); w.writeframes(np.round(x * 127 + 128).astype(np.uint8).tobytes())
        when.append(" ".join(f"{v:.2f}" for v in marks)); print(f"{i:02}: {len(x) / RATE:.1f} s, lines at {when[-1]}")
    open(f"{HERE}/when.txt", "w").write("\n".join(when) + "\n")
if __name__ == "__main__": main(*sys.argv[1:])
