#!/usr/bin/env python3
"""Builds assets/audio/sfx/*.ogg (mono Ogg Vorbis, silence trimmed).

Two sources:
- Kenney "Casino Audio" 1.1 (CC0), copied from ~/asset_packs/kenney_casino-audio/Audio when present.
- Sounds synthesized here with ffmpeg's aevalsrc (sine/triangle tones, filtered noise). They are made for
  this project and released CC0 (see CREDITS.md).

Usage: python3 tools/make_sfx.py        (needs ffmpeg with libvorbis)
"""
import os
import sys
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio", "sfx")
KENNEY = os.path.expanduser("~/asset_packs/kenney_casino-audio/Audio")
RATE = 44100

# id -> Kenney source file
KENNEY_MAP = {
    "ui_click": "chip-lay-1.ogg",
    "ui_open": "card-fan-1.ogg",
    "ui_close": "card-slide-1.ogg",
    "reel_tick": "chips-stack-2.ogg",
    "reel_stop": "card-place-2.ogg",
    "coin": "chips-collide-1.ogg",
    "lever": "dice-grab-1.ogg",
    "lose": "card-shove-2.ogg",
}

TRIM = "silenceremove=start_periods=1:start_threshold=-50dB,areverse," \
       "silenceremove=start_periods=1:start_threshold=-50dB,areverse"


def note(freq, start, dur, amp=0.3, decay=6.0, wave="sin"):
    """One enveloped tone as an ffmpeg expression term."""
    x = "2*PI*%g*(t-%g)" % (freq, start)
    osc = "sin(%s)" % x if wave == "sin" else "(2/PI)*asin(sin(%s))" % x
    return "gte(t,%g)*lt(t,%g)*%g*%s*exp(-(t-%g)*%g)*min(1,(t-%g)*200)" % (
        start, start + dur, amp, osc, start, decay, start)


def noise(start, dur, amp=0.2, decay=10.0):
    return "gte(t,%g)*lt(t,%g)*%g*(2*random(0)-1)*exp(-(t-%g)*%g)" % (start, start + dur, amp, start, decay)


def chord(freqs, start, dur, amp, decay, wave="sin"):
    return [note(f, start, dur, amp / len(freqs) ** 0.5, decay, wave) for f in freqs]


def tier_flash(tier):
    """Noise burst + ping; chord size, pitch and length grow with tier."""
    base = [880, 1175, 1397, 1568][tier]
    length = [0.5, 0.7, 1.0, 1.6][tier]
    freqs = [base, base * 1.5, base * 2, base * 2.5][: tier + 1]
    terms = [noise(0, 0.25, 0.25 + 0.05 * tier, 14 - tier * 2)]
    terms += chord(freqs, 0.0, length, 0.45, 5.0 - tier)
    if tier == 3:  # legendary bell swell
        terms += chord([523.25, 659.25, 783.99, 1046.5], 0.25, 1.35, 0.4, 1.6)
    return " + ".join(terms), length


def tier_reveal(tier):
    base = [523.25, 659.25, 783.99, 1046.5][tier]
    length = [0.25, 0.32, 0.45, 0.6][tier]
    terms = [note(base, 0, length, 0.45, 12 - tier * 2, "tri"), note(base * 2, 0.02, length, 0.15, 14)]
    if tier >= 2:
        terms.append(note(base * 1.5, 0.06, length, 0.2, 9))
    return " + ".join(terms), length


def synth_defs():
    defs = {}
    defs["win_small"] = (" + ".join([note(1318.5, 0, 0.5, 0.4, 7), note(1975.5, 0.12, 0.38, 0.35, 7)]), 0.5)
    arp = [523.25, 659.25, 783.99, 1046.5]
    defs["win_big"] = (" + ".join(note(f, i * 0.11, 0.9 - i * 0.11, 0.35, 4.5, "tri") for i, f in enumerate(arp)), 0.9)
    jack = [note(f, i * 0.09, 0.4, 0.3, 6, "tri") for i, f in enumerate(arp + [f * 2 for f in arp])]
    jack.append("gte(t,0.75)*(%s)*(0.75+0.25*sin(2*PI*7*t))" % " + ".join(
        chord([523.25, 659.25, 783.99, 1046.5, 1568], 0.75, 1.45, 0.55, 1.4)))
    defs["jackpot"] = (" + ".join(jack), 2.2)
    sweep = "0.3*sin(2*PI*(200*t + 700*t*t/(2*1.2)))*min(1,t*3)*(1-t/1.25)"
    defs["summon_charge"] = (sweep + " + " + "0.06*(2*random(0)-1)*t", 1.2)
    for i, name in enumerate(["common", "rare", "epic", "legendary"]):
        defs["summon_flash_" + name] = tier_flash(i)
        defs["reveal_" + name] = tier_reveal(i)
    # Onboarding goal complete: a soft rising two-note chime (G5 -> C6) with a quiet octave shimmer.
    defs["goal_complete"] = (" + ".join([note(783.99, 0, 0.45, 0.32, 7), note(1046.5, 0.1, 0.5, 0.34, 6),
                                         note(2093.0, 0.1, 0.4, 0.08, 9)]), 0.6)
    return defs


def encode(args, out):
    subprocess.run(["ffmpeg", "-v", "error", "-y"] + args + ["-ac", "1", "-c:a", "libvorbis", "-q:a", "3", out], check=True)


def synth(sid, expr, dur):
    src = "aevalsrc='%s':s=%d:d=%g" % (expr.replace("'", ""), RATE, dur)
    encode(["-f", "lavfi", "-i", src, "-af", "afade=t=out:st=%g:d=0.08,alimiter=limit=0.8:level=false,%s" % (max(0.0, dur - 0.08), TRIM)],
           os.path.join(OUT, sid + ".ogg"))


def main():
    os.makedirs(OUT, exist_ok=True)
    # Optional ids on the command line regenerate only those synth sounds (other files stay byte-identical).
    only = set(sys.argv[1:])
    if only:
        for sid, (expr, dur) in synth_defs().items():
            if sid in only:
                synth(sid, expr, dur)
        return
    if os.path.isdir(KENNEY):
        for sid, src in KENNEY_MAP.items():
            encode(["-i", os.path.join(KENNEY, src), "-af", TRIM], os.path.join(OUT, sid + ".ogg"))
    else:
        print("Kenney Casino Audio not found at %s; skipping those ids (they stay silent)." % KENNEY)
    for sid, (expr, dur) in synth_defs().items():
        synth(sid, expr, dur)
    total = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if f.endswith(".ogg"))
    print("Wrote %d files, %.0f KB" % (len([f for f in os.listdir(OUT) if f.endswith(".ogg")]), total / 1024))


if __name__ == "__main__":
    main()
