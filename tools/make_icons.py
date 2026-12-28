from pathlib import Path
from PIL import Image, ImageDraw

root = Path(__file__).resolve().parents[1]
image = Image.new('RGBA', (1024, 1024))
draw = ImageDraw.Draw(image)
draw.rounded_rectangle((0, 0, 1023, 1023), radius=245, fill='#087f72')
for x, height in [(290, 155), (400, 330), (512, 490), (624, 260), (734, 115)]:
    draw.rounded_rectangle((x-28, 512-height/2, x+28, 512+height/2), radius=28, fill='white')
image.save(root / 'windows/runner/resources/app_icon.ico', sizes=[(16,16),(24,24),(32,32),(48,48),(64,64),(128,128),(256,256)])
for density, size in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
    image.resize((size,size), Image.Resampling.LANCZOS).save(root / f'android/app/src/main/res/mipmap-{density}/ic_launcher.png')
(root / 'artifacts').mkdir(exist_ok=True)
image.save(root / 'artifacts/app-icon.png')
