"""Layered vector painting. Units are centimetres from the centre."""
import random as r, math
r.seed(28)
p=print
p('''<svg xmlns="http://www.w3.org/2000/svg" viewBox="-1100 -1100 2200 2200">
<defs>
<radialGradient id="sky"><stop stop-color="#ffdc97" stop-opacity=".24"/><stop offset="1" stop-color="#06152a" stop-opacity=".82"/></radialGradient>
<radialGradient id="fire"><stop stop-color="#ffed8b"/><stop offset=".24" stop-color="#ff822a" stop-opacity=".68"/><stop offset="1" stop-color="#ff4614" stop-opacity="0"/></radialGradient>
<pattern id="tiles" width="360" height="240" patternUnits="userSpaceOnUse">
<rect width="360" height="240" fill="#25333d"/>
<path fill="#516767" d="M2 3H174L178 12V115L7 118 2 110ZM181 4L350 2 358 8V116H183ZM0 123H83L89 130V236H0ZM93 123H263L268 230 259 238H93ZM272 124H360V238H272Z"/>
<path fill="#75867a" d="M2 3H174L6 7 2 94ZM181 4L350 2 235 6 185 12ZM93 123H263L99 128 95 198ZM272 124H360L274 130Z"/>
<path fill="#374951" d="M2 110L93 114 7 118ZM181 57L210 71 219 95 207 72ZM268 230L259 238H151L243 233 250 219 250 230Z"/>
</pattern></defs>
<rect x="-1100" y="-1100" width="2200" height="2200" fill="#102933"/>
<rect x="-875" y="-805" width="1750" height="1610" fill="url(#tiles)"/>''')
def group(x,y,a=0,s=1):p(f'<g transform="translate({x} {y}) rotate({a}) scale({s})">')
def end():p('</g>')
def path(d,c):p(f'<path d="{d}" fill="#{c}"/>')
def oval(x,y,w,h,c):p(f'<ellipse cx="{x}" cy="{y}" rx="{w}" ry="{h}" fill="{c}"/>')
def line(d,c,w):p(f'<path d="{d}" fill="none" stroke="#{c}" stroke-width="{w}"/>')
for i in range(2600):
 group(r.randrange(-870,870),r.randrange(-800,800),r.randrange(-20,20),r.uniform(.25,2))
 path("M-20 0L13 -3 26 0 4 1 9 2Z",r.choice(['a9b69a20','16283b20']))
 end()
for a in (0,180):
 group(0,0,a)
 for x,y,b,l in [(0,-802,0,878),(875,0,90,805)]:
  group(x,y,b)
  for dy,w,c in [(0,90,'16212b'),(0,63,'855043'),(2,40,'492935'),(52,3,'ddab62'),(70,2,'ddab62')]:line(f'M{-l} {dy}h{2*l}',c,w)
  for j in range(-l,l,95):
   group(j,0)
   path('M-36 0L0 -17 36 0 0 15Z','cc894a')
   path('M-24 0L0 -13 23 0 0 9Z','472733')
   end()
  end()
 end()
p('<g opacity=".65">')
for radius,width in [(335,3),(323,9),(300,2),(114,3),(100,8)]:
 p(f'<circle r="{radius}" fill="none" stroke="#d4ae68" stroke-width="{width}"/>')
for i in range(12):
 group(0,0,i*30)
 path('M0 -294Q-12 -237 -51 -189L0 -121 -39 -190Z M0 -294Q15 -238 52 -189L0 -121 37 -191Z M0 -251L22 -191 0 -145 -18 -191Z M0 -343L7 -312 0 -294 -7 -312Z','d4ae68')
 end()
for i in range(5):
 group(0,0,i*72)
 path('M0 -7Q-80 -85 -12 -88L0 -71 12 -88Q80 -85 0 -7','d4ae68')
 end()
p('</g><rect x="-1100" y="-1100" width="2200" height="2200" fill="url(#sky)"/>')
for a in (0,180):
 group(0,0,a)
 for i in range(37):
  group(0,0,r.randrange(-65,65))
  path('M-160 -1100L-90 -623 -21 -585 22 -400 20 -587 110 -650 180 -1100Z','071a2b19')
  end()
 for i in range(480):
  group(r.randint(-860,860),int(-820*r.random()**.37),r.randrange(360),r.uniform(.18,.85))
  path('M-18 3L-6 -5 0 -11 16 0 0 7Z','14182788')
  path('M-19 0L-4 -8 0 -13 14 -4 0 4Z',r.choice(['cf4326','fd9140','962532','ecbd62']))
  end()
 for x in [-700,700]:
  group(x,-560)
  path('M-70 0L-100 106 57 155 89 20Z','061224aa')
  for y,s,c in [(0,1,'101629'),(-16,.96,'967459'),(-18,.8,'302837'),(-53,.62,'161d2c'),(-72,.55,'ef8942'),(-118,.89,'131d2a'),(-127,.85,'7b5345'),(-132,.72,'303443')]:
   group(0,y,0,s)
   path('M-80 0L0 -52 80 0 0 53Z',c)
   end()
  oval(0,-55,174,237,'url(#fire)')
  path('M-37 -87L-6 -66 -6 -28 -37 -49ZM6 -66L37 -87 37 -49 6 -28Z','fff1ae')
  oval(0,-145,14,23,'#141b26')
  end()
 for sign in (-1,1):
  p(f'<g transform="scale({sign} 1)">')
  path('M1100 -180Q862 -422 822 -876L900 -618 941 -560 948 -737 993 -492 1100 -477Z','121425')
  for i in range(72):
   x=r.randrange(130,1120);y=r.randrange(-1100,-830) if x<887 else r.randrange(-1060,240)
   group(x,y,r.randrange(-30,30),r.uniform(.42,1.4))
   for k,c in enumerate(['20152a','531932','912035','c92d27','ff632d']):
    for j in range(9):
     group(r.randrange(-90,90),r.randrange(-31,31)-k*18,r.randrange(-40,40),r.uniform(.4,1.4))
     path('M-60 0L-23 -22 -27 -9 9 -34 3 -20 39 -28 30 -14 61 -4 24 0 33 8 -2 4 -23 17 -18 4Z',c)
     end()
   end()
  end()
 end()
p('</svg>')
