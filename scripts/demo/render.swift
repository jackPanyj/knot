// 介绍视频的动画：读 frames/f001~f013.png（DemoVideoTests 离屏渲染的真实界面）和 knot-1024.png，
// 逐帧画 1920×1080、30fps、42 秒，RGBA 原始数据写到标准输出，由 scripts/make-demo.sh 交给 ffmpeg 编码。
import AppKit
import CoreText
let cs=CGColorSpaceCreateDeviceRGB()
func canvas()->CGContext { CGContext(data:nil,width:1920,height:1080,bitsPerComponent:8,bytesPerRow:7680,space:cs,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)! }
let c=canvas()
func col(_ n:Int,_ a:Double=1)->CGColor {CGColor(red:Double(n>>16)/255,green:Double(n>>8&255)/255,blue:Double(n&255)/255,alpha:a)}
let gold=0xffb453,white=0xf9f8f6,grey=0xb8bdca
func box(_ x:Double,_ y:Double,_ w:Double,_ h:Double)->CGRect {CGRect(x:x,y:1080-y-h,width:w,height:h)}
func path(_ r:CGRect,_ d:Double)->CGPath {CGPath(roundedRect:r,cornerWidth:d,cornerHeight:d,transform:nil)}
func rect(_ x:Double,_ y:Double,_ w:Double,_ h:Double,_ d:Double,_ n:Int,_ a:Double=1){c.setFillColor(col(n,a));c.addPath(path(box(x,y,w,h),d));c.fillPath()}
func label(_ s:String,_ x:Double,_ y:Double,_ size:Double,_ color:Int=0xf9f8f6,_ center:Bool=false,_ bold:Bool=true){
let font=NSFont(name:bold ? "PingFangSC-Semibold":"PingFangSC-Regular",size:size)!
let line=CTLineCreateWithAttributedString(NSAttributedString(string:s,attributes:[.font:font,.foregroundColor:NSColor(cgColor:col(color))!]))
let width=CTLineGetTypographicBounds(line,nil,nil,nil)
c.textPosition=CGPoint(x:x-(center ? width/2:0),y:1080-y-size*0.36);CTLineDraw(line,c)
}
func load(_ file:String)->CGImage {CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(URL(fileURLWithPath:file) as CFURL,nil)!,0,nil)!}
let icon=load("knot-1024.png")
var shots=[Int:CGImage]()
for i in 2...12 {
let r:[Int] = i<=8 ? [76,59,488,309] : [[190,59,260,261],[139,59,362,222],[144,59,352,262],[104,59,432,262]][i-9]
shots[i]=load(String(format:"frames/f%03d.png",i)).cropping(to:CGRect(x:r[0]*4,y:r[1]*4,width:r[2]*4,height:r[3]*4))!
}
c.setFillColor(col(0x0c0e14));c.fill(CGRect(x:0,y:0,width:1920,height:1080))
for (x,y,n) in [(1540,860,0x293048),(240,20,0x37231f)] {
let p=CGPoint(x:x,y:y)
c.drawRadialGradient(CGGradient(colorsSpace:cs,colors:[col(n),col(n,0)] as CFArray,locations:nil)!,startCenter:p,startRadius:0,endCenter:p,endRadius:1160,options:[])
}
let bg=c.makeImage()!
func ease(_ x:Double)->Double {let v=min(1,max(0,x));return v*v*(3-2*v)}
func card(_ id:Int,_ x:Double,_ y:Double,_ w:Double,_ limit:Double=1000){
let im=shots[id]!,h=w*Double(im.height)/Double(im.width),r=box(x-w/2,y,w,min(h,limit)),p=path(r,25)
c.saveGState();c.setShadow(offset:CGSize(width:0,height:-22),blur:48,color:col(0,0.58));c.setFillColor(col(0x222222));c.addPath(p);c.fillPath();c.restoreGState()
c.saveGState();c.addPath(p);c.clip();c.draw(im,in:box(x-w/2,y,w,h));c.restoreGState()
c.addPath(p);c.setStrokeColor(col(white,0.23));c.setLineWidth(1.6);c.strokePath()
}
let starts:[Double]=[0,3.6,7.5,10,14.6,19,23,27,29.6,37.6,42]
let zh=["","一键唤出工作台","搜命令，直接执行","按 Tab 问 AI","多种译文，一屏对照","找回复制过的内容","给截图换个背景","把剪贴板钉在屏幕上"]
let en=["","Launch apps and check your widgets","Find and run commands","Ask a question, then follow up","Compare translations at a glance","Search your clipboard history","Frame your screenshots","Pin a clipping for reference"]
c.interpolationQuality = .high
for f in 0..<1260 {autoreleasepool {
let t=Double(f)/30,i=starts.lastIndex(where:{$0<=t})!,u=t-starts[i],left=starts[i+1]-t,q=u/(u+left)
c.draw(bg,in:box(0,0,1920,1080))
let a=i==0 ? 1:ease(u/0.32),b=i==9 ? 1:ease(left/0.24)
c.saveGState();c.setAlpha(a*b);c.beginTransparencyLayer(auxiliaryInfo:nil)
c.translateBy(x:0,y:38*(1-b)-65*(1-a))
if i==0 || i==9 {
let intro=i==0,w=(intro ? 268.0:232.0)+20*q-48*(1-ease(u/0.6))
c.draw(icon,in:box(960-w/2,339-w/2,w,w))
if intro {
label("Knot",960,526,62,gold,true)
label("一个 App，顶替五个",960,669,102,white,true)
label("Five tools in one tiny menu bar app",960,794,38,grey,true,false)
} else {
label("github.com/jackPanyj/knot",960,555,81,white,true)
label("开源  ·  免费  ·  macOS 14+",960,699,48,gold,true)
label("Knot for macOS   /   Free and open source",960,793,32,grey,true,false)
}
} else if i<8 {
let side=i==4
let x=side ? 144.0:960.0,y=side ? 419.0:113.0
label(zh[i],x,y,side ? 70:65,white,!side)
label(en[i],x,y+83,34,grey,!side,false)
if side {rect(144,319,78,6,3,gold);card(9,1350,123-34*q,830+60*q)}
else if i==1 {card(2,960,270-21*q,1160+75*q)}
else if i==2 {card(u<0.63 ? 3:4,960,290,1480+120*q,688)}
else if i==3 {card(u<0.84 ? 5:u<1.58 ? 6:u<2.4 ? 7:8,960,330-24*q,1570+108*q,475)}
else if i==5 {card(10,960,290-22*q,1150+108*q)}
else if i==6 {card(11,960,272-24*q,946+98*q)}
else {card(12,960,270-18*q,1150+113*q)}
} else {
let j=min(3,Int(u/2)),v=u-Double(j)*2
for k in 0...3 {
let X=435+Double(k)*350,active=j==k
let rise=active ? 30*ease(v/0.25):0
let Y=439.0-rise
rect(X-129,Y-129,258,258,56,active ? gold:0x252833)
let ink=active ? 0x1a1514:grey
switch k {
case 0:
rect(X-61,Y-42,122,84,14,ink);rect(X-52,Y-33,104,66,7,active ? gold:0x252833)
let r=active ? 17+4*sin(v*9):17
rect(X-r,Y-r,2*r,2*r,r,ink)
case 1:label("中 / A",X,Y,52,ink,true)
case 2:label(active && v>0.8 ? "629":"628",X,Y-9,62,ink,true);rect(X-54,Y+45,active ? 108*(1-v/2):108,6,3,ink)
default:
for m in 0...3 {let h=Double(36+m*22)*(active ? 0.5+0.5*ease(v*2):1);rect(X-60+Double(m)*32,Y+52-h,22,h,7,ink)}
}
}
label(["录屏，自带摄像头小窗","实时双语字幕","两步验证码","一眼看清 AI 额度"][j],960,706,74,white,true)
label(["Record your screen with a camera overlay","Live bilingual captions  ·  macOS 26+","Two-factor authentication codes","Track your AI usage"][j],960,808,37,grey,true,false)
}
c.endTransparencyLayer();c.restoreGState()
if i>0 && i<9 {rect(0,1075,1920*(t-3.6)/34,5,0,gold)}
FileHandle.standardOutput.write(Data(bytesNoCopy:c.data!,count:7680*1080,deallocator:.none))
}}
