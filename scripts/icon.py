from PIL import Image,ImageDraw
from pathlib import Path
art=Image.new("RGBA",(1024,1024))
draw=ImageDraw.Draw(art)
draw.rounded_rectangle((36,36,988,988),radius=221,fill="#16191d")
draw.rounded_rectangle((149,195,875,829),radius=92,outline="#444e57",width=35)
draw.line([(282,348),(436,493),(282,638)],fill="#60d9b2",width=62,joint="curve")
draw.rounded_rectangle((492,597,744,653),radius=18,fill="#8ab6ff")
art.save("assets/desk.png")
art.save("windows/runner/resources/app_icon.ico", sizes=[(i,i) for i in [16,24,32,48,64,128,256]])
for d,w in [('mdpi',48),('hdpi',72),('xhdpi',96),('xxhdpi',144),('xxxhdpi',192)]:
 art.resize((w,w),Image.Resampling.LANCZOS).save(f'android/app/src/main/res/mipmap-{d}/ic_launcher.png')