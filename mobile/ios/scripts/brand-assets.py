#!/usr/bin/env python3
"""The iOS app's wordmark images and app icons, from the Android app's own
outlines (android/app/src/main/res/drawable/ic_launcher_foreground.xml, made
by RIVER's apps/mobile/scripts/wordmark-vectors.py from Inter Tight). One
drawing for both phones; the brand is the « RIVER ERP » wordmark, no icon mark.

    python3 mobile/ios/scripts/brand-assets.py      (needs rsvg-convert: brew install librsvg)

Writes:
    Shared/Brand.xcassets   WordmarkRiver / WordmarkErp (template vectors, tinted in
                            code) and the colours, light + dark — the Android app's
                            own values (res/values*/colors.xml), app and widgets alike
    App/Assets.xcassets     AppIcon, 1024 px, light / dark / tinted appearances
"""
import json, re, subprocess, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
MOBILE = HERE.parents[1]
SRC = MOBILE / 'android/app/src/main/res/drawable/ic_launcher_foreground.xml'
ASSETS = HERE.parent / 'App/Assets.xcassets'
BRAND = HERE.parent / 'Shared/Brand.xcassets'

paths = re.findall(r'android:pathData="([^"]+)"', SRC.read_text())
assert len(paths) == 2, 'expected RIVER and ERP paths'


def bbox(d):
    """The outline's bounds, walking the path (absolute M L H V Q Z, which is
    all the Android vector uses). Pairing raw numbers as x/y would swap them
    after every H or V, which take one number — the wordmark came out clipped."""
    xs, ys = [], []
    x = y = 0.0
    for cmd, args in re.findall(r'([MLHVQZ])([^MLHVQZ]*)', d):
        n = [float(v) for v in re.findall(r'-?\d*\.?\d+(?:e-?\d+)?', args)]
        if cmd in 'ML':
            for i in range(0, len(n), 2):
                x, y = n[i], n[i + 1]; xs.append(x); ys.append(y)
        elif cmd == 'H':
            for v in n:
                x = v; xs.append(x); ys.append(y)
        elif cmd == 'V':
            for v in n:
                y = v; xs.append(x); ys.append(y)
        elif cmd == 'Q':
            for i in range(0, len(n), 4):
                xs += [n[i], n[i + 2]]; ys += [n[i + 1], n[i + 3]]
                x, y = n[i + 2], n[i + 3]
    assert not re.search(r'[a-z]', re.sub(r'e-?\d', '', d)), 'relative path commands are not handled'
    return min(xs), min(ys), max(xs), max(ys)


def svg(d, box, fill, pad=0.0):
    x0, y0, x1, y1 = box
    w, h = x1 - x0 + 2 * pad, y1 - y0 + 2 * pad
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x0 - pad:.3f} {y0 - pad:.3f} {w:.3f} {h:.3f}" '
            f'width="{w * 10:.1f}" height="{h * 10:.1f}"><path fill="{fill}" d="{d}"/></svg>')


def imageset(name, svg_text):
    d = BRAND / f'{name}.imageset'
    d.mkdir(parents=True, exist_ok=True)
    (d / f'{name}.svg').write_text(svg_text)
    (d / 'Contents.json').write_text(json.dumps({
        'images': [{'filename': f'{name}.svg', 'idiom': 'universal'}],
        'info': {'author': 'xcode', 'version': 1},
        'properties': {'preserves-vector-representation': True, 'template-rendering-intent': 'template'},
    }, indent=2))


def rgb(hexa):
    h = hexa.lstrip('#')
    return {'red': f'0x{h[0:2]}', 'green': f'0x{h[2:4]}', 'blue': f'0x{h[4:6]}', 'alpha': '1.000'}


def colorset(name, light, dark):
    d = BRAND / f'{name}.colorset'
    d.mkdir(parents=True, exist_ok=True)
    (d / 'Contents.json').write_text(json.dumps({
        'colors': [
            {'color': {'color-space': 'srgb', 'components': rgb(light)}, 'idiom': 'universal'},
            {'appearances': [{'appearance': 'luminosity', 'value': 'dark'}],
             'color': {'color-space': 'srgb', 'components': rgb(dark)}, 'idiom': 'universal'},
        ],
        'info': {'author': 'xcode', 'version': 1},
    }, indent=2))


BRAND.mkdir(parents=True, exist_ok=True)
(BRAND / 'Contents.json').write_text(json.dumps({'info': {'author': 'xcode', 'version': 1}}, indent=2))
# name: (light, dark) — the Android app's values/ and values-night/ colours.
for name, (light, dark) in {
    'AccentColor': ('#0A0A0B', '#FAFAFA'),       # wordmark_on_splash: the brand ink
    'ShellBackground': ('#F9FAFB', '#050505'),   # shell_background (the web app's --bg-primary)
    'Surface': ('#FFFFFF', '#111113'),           # widget_surface
    'Tile': ('#F4F4F5', '#1F1F22'),              # widget_tile
    'Ink': ('#0A0A0B', '#FAFAFA'),               # widget_ink
    'Muted': ('#71717A', '#A1A1AA'),             # widget_muted
    'Danger': ('#B91C1C', '#F87171'),            # widget_danger
    'Warning': ('#B45309', '#FBBF24'),           # widget_warning
    'Success': ('#15803D', '#4ADE80'),           # widget_success
}.items():
    colorset(name, light, dark)

river, erp = paths
imageset('WordmarkRiver', svg(river, bbox(river), '#000'))
imageset('WordmarkErp', svg(erp, bbox(erp), '#000'))

# The splash: ONE picture for the launch screen (Info.plist UILaunchScreen)
# AND LaunchCover.swift, which draws this same asset at its natural size in
# the same place — the system screen hands over to the app's cover without
# a jump. RIVER over ERP, SPLASH_WIDTH pt wide, ink and muted per appearance.
# iOS caches the rendered launch image (SpringBoard) beyond an update and even
# an uninstall: a changed picture shows the OLD one — and a renamed one showed
# a blank launch screen — until the phone restarts. Measured on the Simulator;
# after changing this asset, restart the device once to see the new splash.
SPLASH_WIDTH = 160
def launch(ink, muted):
    x0 = min(bbox(river)[0], bbox(erp)[0]); y0 = min(bbox(river)[1], bbox(erp)[1])
    x1 = max(bbox(river)[2], bbox(erp)[2]); y1 = max(bbox(river)[3], bbox(erp)[3])
    w, h = x1 - x0, y1 - y0
    pts = SPLASH_WIDTH / w
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="{x0:.3f} {y0:.3f} {w:.3f} {h:.3f}" '
            f'width="{w * pts:.1f}" height="{h * pts:.1f}"><path fill="{ink}" d="{river}"/>'
            f'<path fill="{muted}" d="{erp}"/></svg>')


d = BRAND / 'LaunchWordmark.imageset'
d.mkdir(parents=True, exist_ok=True)
(d / 'light.svg').write_text(launch('#0A0A0B', '#71717A'))
(d / 'dark.svg').write_text(launch('#FAFAFA', '#A1A1AA'))
(d / 'Contents.json').write_text(json.dumps({
    'images': [
        {'filename': 'light.svg', 'idiom': 'universal'},
        {'appearances': [{'appearance': 'luminosity', 'value': 'dark'}], 'filename': 'dark.svg', 'idiom': 'universal'},
    ],
    'info': {'author': 'xcode', 'version': 1},
    'properties': {'preserves-vector-representation': True},
}, indent=2))

# App icon: RIVER over ERP, centred, RIVER 62 % of the side (the Android
# foreground is a 108 canvas centred on 0,0 with RIVER 44 wide).
SIDE = 1024
s = SIDE * 0.62 / 44


def icon(bg, ink, muted, muted_alpha=1.0):
    rect = f'<rect width="{SIDE}" height="{SIDE}" fill="{bg}"/>' if bg else ''
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIDE}" height="{SIDE}" viewBox="0 0 {SIDE} {SIDE}">{rect}'
            f'<g transform="translate({SIDE / 2} {SIDE / 2}) scale({s:.5f})">'
            f'<path fill="{ink}" d="{river}"/><path fill="{muted}" fill-opacity="{muted_alpha}" d="{erp}"/></g></svg>')


ASSETS.mkdir(parents=True, exist_ok=True)
(ASSETS / 'Contents.json').write_text(json.dumps({'info': {'author': 'xcode', 'version': 1}}, indent=2))
d = ASSETS / 'AppIcon.appiconset'
d.mkdir(parents=True, exist_ok=True)
variants = {
    # The web app's neutrals (public/mobile/index.html): paper and ink.
    'icon-light.png': icon('#FFFFFF', '#0A0A0B', '#71717A'),
    # Dark: no background — iOS lays its own dark backdrop under it.
    'icon-dark.png': icon(None, '#FAFAFA', '#A1A1AA'),
    # Tinted / clear: grayscale on nothing, the system tints by luminance.
    'icon-tinted.png': icon(None, '#FFFFFF', '#FFFFFF', 0.6),
}
with tempfile.TemporaryDirectory() as tmp:
    for name, text in variants.items():
        src = Path(tmp) / (name + '.svg')
        src.write_text(text)
        subprocess.run(['rsvg-convert', '-w', str(SIDE), '-h', str(SIDE), '-o', str(d / name), str(src)], check=True)
(d / 'Contents.json').write_text(json.dumps({
    'images': [
        {'filename': 'icon-light.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'},
        {'appearances': [{'appearance': 'luminosity', 'value': 'dark'}],
         'filename': 'icon-dark.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'},
        {'appearances': [{'appearance': 'luminosity', 'value': 'tinted'}],
         'filename': 'icon-tinted.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'},
    ],
    'info': {'author': 'xcode', 'version': 1},
}, indent=2))
print('wrote', ASSETS)
