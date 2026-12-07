"""Generate two translucent cloud sprites for the distant atlas view."""
from PIL import Image, ImageFilter
import numpy as np
from pathlib import Path

out = Path(__file__).resolve().parents[1] / "App" / "Resources"
rng = np.random.default_rng(324)
w, h = 480, 188
y, x = np.mgrid[0:h, 0:w].astype(float)
x = (x+.5)/w
y = (y+.5)/h
for i, lobes in enumerate([
    [(0.15,.61,.10,.14,.70),(.30,.53,.15,.20,.86),(.42,.39,.14,.22,1.10),(.55,.49,.17,.24,.95),(.72,.55,.16,.18,.84),(.86,.61,.10,.13,.55)],
    [(.15,.63,.11,.11,.52),(.30,.60,.16,.17,.83),(.43,.47,.11,.21,.88),(.55,.44,.13,.25,1.04),(.65,.52,.13,.20,.80),(.80,.59,.14,.15,.56)]
], start=1):
    detail = np.zeros_like(x)
    for cells, amplitude in [(6,.20),(14,.14),(30,.07),(60,.032)]:
        small = Image.fromarray(rng.integers(0,255,(max(3,cells//3),cells),dtype=np.uint8))
        detail += (np.asarray(small.resize((w,h), Image.Resampling.BICUBIC))/255 - .5)*amplitude
    density = np.zeros_like(x)
    for cx,cy,sx,sy,gain in lobes:
        density = np.maximum(density,gain*np.exp(-.5*((x-cx)/sx)**2-.5*((y-cy)/sy)**2))
    density += detail
    border = np.clip(x/.12,0,1)*np.clip((1-x)/.12,0,1)*np.clip(y/.19,0,1)*np.clip((1-y)/.21,0,1)
    alpha = np.clip((density-.19)*1.4,0,1)**1.35*border
    shade = np.clip(.97-.14*y+detail*.35,.73,1)
    rgb=np.stack((shade, np.clip(shade+.008,0,1), np.clip(shade+.018,0,1), alpha),axis=-1)
    Image.fromarray((rgb*255).astype(np.uint8)).save(out/f"Mir-cloud-{i}.png",optimize=True)
