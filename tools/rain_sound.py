"""Три варианта залпа следопытки. Из корня игры запустить python3 tools/rain_sound.py."""

from math import exp, pi, sin, tau
from pathlib import Path
from random import Random
import struct
import wave


RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "assets/audio/sfx"


def volley(seed):
	rng = Random(seed)
	data = [0.] * int(.42 * RATE)
	# Несколько коротких свистов, в конце каждого слышен удар по земле.
	for i in range(7):
		at = int(RATE * (.012 + i * rng.uniform(.017, .032)))
		flight = rng.uniform(.065, .135)
		tone = rng.uniform(830, 2090)
		strength = rng.uniform(.3, 1.) if i else 1.1
		body = rng.uniform(108, 217)
		low = mid = 0.
		for index in range(at, len(data)):
			t = (index-at) / RATE
			noise = rng.uniform(-1, 1)
			low += .065 * (noise-low)
			mid += .48 * (noise-mid)
			if t < flight:
				u = t / flight
				turbulence = (mid-low) * .53 + (noise-mid) * .15
				signal = u*u * (sin(pi*u)**.6) * (turbulence + .085*sin(tau*t*tone*(1.15-.27*u)))
			else:
				x = t-flight
				signal = .34*sin(tau*x*body*(1+.26*exp(-65*x))) * exp(-48*x)
				signal += (noise * .39 + mid * .13) * exp(-205*x) + low * .9 * exp(-33*x)
				signal += .09*sin(tau*x*body*3.4) * exp(-65*x)
			data[index] += signal * strength
	# Ранние отражения и пологий хвост, чтобы не было щелчка на стыке.
	for delay, volume in ((.035, .15), (.059, .1), (.081, .06)):
		step = int(delay * RATE)
		for i in range(step, len(data)):
			data[i] += volume * data[i-step]
	scale = 27000 / max(map(abs, data))
	pcm = [round(v * scale * min(1., (len(data)-i) / 800)) for i, v in enumerate(data)]
	return struct.pack("<%dh" % len(pcm), *pcm)


if __name__ == "__main__":
	for i, tag in enumerate(("", "_2", "_3")):
		with wave.open(str(OUT / ("ranger_rain" + tag + ".wav")), "wb") as file:
			file.setparams((1, 2, RATE, 0, "NONE", ""))
			file.writeframes(volley(785+i))
