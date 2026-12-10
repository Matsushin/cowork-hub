from PIL import Image, ImageDraw, ImageFont
S=1024; SS=4; W=S*SS
bg=(0,122,85); white=(255,255,255); mint=(167,243,208)
img=Image.new("RGB",(W,W),bg); d=ImageDraw.Draw(img)
# speech bubble (assistant) 
x0,y0,x1,y1=int(W*.16),int(W*.20),int(W*.84),int(W*.72)
d.rounded_rectangle((x0,y0,x1,y1),radius=int(W*.10),fill=white)
d.polygon([(int(W*.30),y1-10),(int(W*.26),int(W*.84)),(int(W*.44),y1-10)],fill=white)
# "ee" text
font=ImageFont.truetype("/System/Library/Fonts/Avenir Next.ttc",int(W*.34),index=0)
for i in range(12):
    f=ImageFont.truetype("/System/Library/Fonts/Avenir Next.ttc",int(W*.34),index=i)
    if "Bold" in f.getname()[1] and "Italic" not in f.getname()[1]: font=f; break
t="ee"; bb=d.textbbox((0,0),t,font=font)
tw,th=bb[2]-bb[0],bb[3]-bb[1]
cx=int(W*.39); cy=(y0+y1)//2
d.text((cx-tw//2-bb[0],cy-th//2-bb[1]),t,font=font,fill=bg)
# bar chart (analytics)
bw=int(W*.045); gap=int(W*.025); base=int(cy+th//2); bx=int(W*.585)
for k,h in enumerate([.09,.15,.22]):
    xx=bx+k*(bw+gap); d.rounded_rectangle((xx,base-int(W*h),xx+bw,base),radius=bw//3,fill=(16,185,129))
img=img.resize((S,S),Image.LANCZOS)
img.save("/private/tmp/claude-501/s/885650098021/scratchpad/icon/ee-office-slack-icon.png")
print(font.getname())
