# The guide's pages (anisched-site/guide), in five languages: the text is in
# guide_pages.py, a button's name in it is {itsKey} of strings.dart, a
# picture is one of tool/capture/guide_shots_test.dart. Stops at a name or a
# picture that is not there. Run after the shots:
#   python3 tool/guide/build.py <path to anisched-site>
import re,os,sys
REPO=os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
if len(sys.argv)<2: sys.exit('which anisched-site?')
L=['ja','ko','en','fr','zhHans']
src=open(REPO+'/lib/src/ui/text/strings.dart').read()
lit=r"(?:'(?:[^'\\]|\\.)*'|\"(?:[^\"\\]|\\.)*\")"
T={}
for m in re.finditer(r"^  (\w+)\(\s*((?:%s\s*,?\s*)+)\)[,;]"%lit,src,flags=re.M):
    a=[x[1:-1].replace("\\'","'") for x in re.findall(lit,m[2])]
    if len(a)>=5: T[m[1]]=dict(en=a[0],ja=a[1],ko=a[2],fr=a[3],zhHans=a[4])
def key(k):
    pc=['Ctrl','Shift',k[1:]] if k[0]=='^' else ['Ctrl',k]
    mac=['⌘','⇧',k[1:]] if k[0]=='^' else ['⌘',k]
    return ''.join('<kbd class="k-pc">%s</kbd>'%x for x in pc)+''.join('<kbd class="k-mac">%s</kbd>'%x for x in mac)
def fill(s,l):
    def f(m):
        k=m[1]
        if k not in T: sys.exit('no label '+k)
        v=T[k][l]
        if '{' in v: v=re.sub(r'\s*[·:：]?\s*\{\w+\}\s*','',v)
        return '**%s**'%v
    s=re.sub(r'\{(\w+)\}',f,s)
    s=re.sub(r'\[\[(.+?)\]\]',lambda m:key(m[1]),s)
    return s
used=set()
APP=REPO+'/build/guide-shots/'
def path(n,l):
    if os.path.exists(APP+l+'/img/'+n+'.png'): used.add(l+'/img/'+n); return 'img/%s.png'%n
    if os.path.exists(APP+'img/'+n+'.png'): used.add('img/'+n); return '../img/%s.png'%n
    sys.exit('no picture '+n)
# blocks: ('h',5 texts) ('p',5) ('i',name) ('ph',name,...) ('t',[(pics,5 texts),...]) ('l',[5 texts,...])
def page(blocks,l):
    i=L.index(l); o=[]
    for b in blocks:
        k=b[0]
        if k=='h1': o.append('# '+fill(b[1][i],l))
        elif k=='h': o.append('## '+fill(b[1][i],l).replace('**',''))
        elif k=='p': o.append(fill(b[1][i],l))
        elif k=='i': o.append('![](%s)'%path(b[1],l))
        elif k=='ph': o.append('|'+' |'*len(b[1:])+'\n|'+'---|'*len(b[1:])+'\n|'+'|'.join(" ![](%s ':class=panel') "%path(n,l) for n in b[1:])+'|')
        elif k=='t': o.append('| | |\n|---|---|\n'+'\n'.join('| %s | %s |'%(' '.join("![](%s ':class=icon :no-zoom')"%path(n,l) for n in p.split()),fill(t[i],l)) for p,t in b[1]))
        elif k=='l': o.append('\n'.join('- '+fill(t[i],l) for t in b[1]))
    return '\n\n'.join(o)+'\n'
exec(open(os.path.dirname(os.path.abspath(__file__))+'/guide_pages.py').read())
out=sys.argv[1].rstrip('/')+'/guide/'
import shutil,glob
names=['','start','screen','add','charts','card','timer']
for l in L:
    for n in names:
        t=page(P[n or 'README'],l)
        t=t.replace('(/start)','(/%s/start)'%l)
        for x in names[1:]: t=t.replace('](%s)'%x,'](/%s/%s)'%(l,x))
        open(out+l+'/'+(n or 'README')+'.md','w').write(t)
    open(out+l+'/_sidebar.md','w').write(''.join('- [%s](/%s/%s)\n'%(P[n or 'README'][0][1][L.index(l)],l,n) for n in names))
from PIL import Image
for d in ['']+[l+'/' for l in L]:
    os.makedirs(out+d+'img',exist_ok=True)
    for f in glob.glob(out+d+'img/*.png'): os.remove(f)
# the part of a wide picture that is being explained
CROP={'bar-picked':(150,0,2560,900),'bar-move':(1100,0,2560,460),'bar-length':(150,0,1700,460),'empty-days':(1100,0,2560,460),
  'add-recent':(560,0,1464,76),'add-roles':(0,0,1100,264),'add-dates':(0,0,800,168)}
from PIL import ImageChops
def clean(u,im):
    w=Image.new('RGBA',im.size,'white'); w.alpha_composite(im); im=w.convert('RGB')
    n=u.split('/')[-1]
    if n in CROP: im=im.crop(CROP[n])
    if n=='card':  # blank below the last row
        box=ImageChops.difference(im,Image.new('RGB',im.size,im.getpixel((im.width//2,im.height-30)))).convert('L').point(lambda v:255 if v>12 else 0).crop((20,0,im.width-20,im.height)).getbbox()
        im=im.crop((0,0,im.width,min(im.height,box[3]+40)))
    return im
tot=0
for u in used:
    im=clean(u,Image.open(APP+u+'.png').convert('RGBA'))
    im=im.quantize(256,dither=Image.Dither.NONE) if im.width>500 else im
    im.save(out+u+'.png',optimize=True); tot+=os.path.getsize(out+u+'.png')
print(len(used),'pictures',tot//1024,'KB')
