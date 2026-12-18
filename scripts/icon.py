"""Regenerate Windows, Android, macOS, and iOS app icons from assets/desk.png."""
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
art = Image.open(ROOT / 'assets/desk.png').convert('RGBA')

art.save(
    ROOT / 'windows/runner/resources/app_icon.ico',
    sizes=[(i, i) for i in (16, 24, 32, 48, 64, 128, 256)],
)

for density, width in (('mdpi', 48), ('hdpi', 72), ('xhdpi', 96), ('xxhdpi', 144), ('xxxhdpi', 192)):
    art.resize((width, width), Image.Resampling.LANCZOS).save(
        ROOT / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png'
    )

mac_dir = ROOT / 'macos/Runner/Assets.xcassets/AppIcon.appiconset'
for width in (16, 32, 64, 128, 256, 512, 1024):
    pad = round(width * 100 / 1024)
    inner = width - 2 * pad
    canvas = Image.new('RGBA', (width, width), (0, 0, 0, 0))
    canvas.paste(art.resize((inner, inner), Image.Resampling.LANCZOS), (pad, pad))
    canvas.save(mac_dir / f'app_icon_{width}.png')

ios_dir = ROOT / 'ios/Runner/Assets.xcassets/AppIcon.appiconset'
ios_bg = Image.new('RGB', art.size, (238, 245, 247))
ios_bg.paste(art, (0, 0), art)
ios_sizes = {
    'Icon-App-20x20@1x.png': 20,
    'Icon-App-20x20@2x.png': 40,
    'Icon-App-20x20@3x.png': 60,
    'Icon-App-29x29@1x.png': 29,
    'Icon-App-29x29@2x.png': 58,
    'Icon-App-29x29@3x.png': 87,
    'Icon-App-40x40@1x.png': 40,
    'Icon-App-40x40@2x.png': 80,
    'Icon-App-40x40@3x.png': 120,
    'Icon-App-60x60@2x.png': 120,
    'Icon-App-60x60@3x.png': 180,
    'Icon-App-76x76@1x.png': 76,
    'Icon-App-76x76@2x.png': 152,
    'Icon-App-83.5x83.5@2x.png': 167,
    'Icon-App-1024x1024@1x.png': 1024,
}
for name, width in ios_sizes.items():
    ios_bg.resize((width, width), Image.Resampling.LANCZOS).save(ios_dir / name)
