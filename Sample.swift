import Foundation
import CoreText
import CoreGraphics

// Original synthetic support dashboard. Fixture labels are explicit, only for the walkthrough.
func sample(profile:Bool=false) -> (CGImage,[Mark]) {
    let g=bitmap(1600,1120)!
    g.scaleBy(x:2,y:2)
    func col(_ hex:Int)->CGColor {CGColor(red:CGFloat(hex>>16)/255,green:CGFloat((hex>>8)&255)/255,blue:CGFloat(hex&255)/255,alpha:1)}
    func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ c:Int,_ rad:CGFloat=0) {
        g.setFillColor(col(c)); g.addPath(CGPath(roundedRect:CGRect(x:x,y:560-y-h,width:w,height:h),cornerWidth:rad,cornerHeight:rad,transform:nil)); g.fillPath()
    }
    let ink=0xFAF9FF, muted=0xC1C6DE, purple=0xCABDFF, line=0x424760
    func t(_ str:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:Int,_ font:String="HelveticaNeue")->CGFloat {
        let a:[NSAttributedString.Key:Any]=[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName(font as CFString,size,nil),NSAttributedString.Key(kCTForegroundColorAttributeName as String):col(color)]
        let l=CTLineCreateWithAttributedString(NSAttributedString(string:str,attributes:a))
        g.textPosition=CGPoint(x:x,y:560-y);CTLineDraw(l,g)
        return CGFloat(CTLineGetTypographicBounds(l,nil,nil,nil))
    }
    var marks=[Mark]()
    func field(_ s:String,_ x:CGFloat,_ y:CGFloat,_ kind:String,_ risk:Risk,_ score:Int,_ note:String) {
        let width=t(s,x,y,16,ink,"HelveticaNeue-Medium")
        marks.append(Mark(type:kind,risk:risk,score:score,reason:note,box:CGRect(x:(x-4)*2,y:(y-17)*2,width:(width+8)*2,height:46)))
    }
    // A fictitious issue in a dark workspace, with an original night landscape.
    box(0,0,800,560,0x25293D)
    g.saveGState()
    g.clip(to:CGRect(x:0,y:400,width:800,height:160))
    let sky = CGGradient(colorsSpace:CGColorSpaceCreateDeviceRGB(),
                         colors:[col(0x191D32),col(0x353265),col(0x7564BA),col(0xE8ABB3)] as CFArray,
                         locations:[0,0.49,0.81,1])!
    g.drawLinearGradient(sky,start:CGPoint(x:290,y:550),end:CGPoint(x:735,y:365),
                         options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
    func disc(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat,_ color:Int) {
        g.setFillColor(col(color));g.fillEllipse(in:CGRect(x:x-r,y:560-y-r,width:2*r,height:2*r))
    }
    for i in 1...34 {
        disc(CGFloat(450+(i*557)%340),CGFloat(8+(i*i*73)%94),i%8==0 ? 1.35:0.65,0xE1DEFF)
    }
    disc(669,72,31,0xFFE4CB)
    func ridge(_ c:Int,_ pts:[(Int,Int)]) {
        g.setFillColor(col(c)); g.beginPath();g.move(to:CGPoint(x:0,y:390))
        for p in pts {g.addLine(to:CGPoint(x:p.0,y:560-p.1))}
        g.addLine(to:CGPoint(x:800,y:390));g.closePath();g.fillPath()
    }
    ridge(0x796FBA,[(394,169),(509,126),(539,130),(604,91),(633,103),(664,89),(707,111),(800,76)])
    ridge(0x514D93,[(410,163),(511,97),(540,107),(573,92),(620,115),(657,124),(741,74),(764,87),(800,81)])
    ridge(0x393A6C,[(451,158),(527,132),(569,136),(638,105),(679,112),(726,99),(800,121)])
    ridge(0x25293D,[(0,159),(405,159),(503,141),(558,146),(658,118),(698,127),(800,83)])
    g.restoreGState()
    box(36,27,24,24,0x9585EF,7)
    box(42,33,12,4,0xFFFFFF,2);box(42,41,8,4,0xFFFFFF,2)
    _=t("Relay",70,46,19,ink,"HelveticaNeue-Bold")
    _=t("/   Engineering   /   AUTH-218",139,45,14,purple,"HelveticaNeue-Medium")
    _=t("Sign-in fails after verification",35,111,28,ink,"HelveticaNeue-Bold")
    box(34,163,732,268,0x30354C,13)
    _=t("Attempt details",58,200,17,ink,"HelveticaNeue-Bold")
    _=t("Today, 09:42",650,199,13,muted)
    let names=["Account","Verification code","Build","Phone","Local folder"]
    for i in 0..<5 {
        let y=CGFloat(247+i*40)
        box(58,y-25,684,1,line);_=t(names[i],58,y,15,muted)
    }
    field("nova.lee@example.com",294,247,"邮箱",.medium,95,"账户栏中的个人邮箱")
    field("482731",294,287,"验证码",.high,96,"旁边有 Verification code 标签")
    field("563108",294,327,"构建或工单号",.low,12,"Build 通常用于排查版本问题")
    field("+1 202-555-0147",294,367,"电话",.medium,89,"符合电话号码格式")
    field("/Users/nova/Studio",294,407,"本机路径",.medium,91,"文件夹包含本机账户名")
    _=t("Reported by",38,472,15,muted)
    field("nova.lee@example.com",190,472,"邮箱",.medium,95,"报告人邮箱，与账户栏相同")
    _=t("Support",38,512,15,muted)
    field("help@example.org",190,512,"支持邮箱",.low,45,"可能是公开邮箱，建议确认")
    if profile {
        _=t("Home address",493,247,15,muted)
        _=t("42 Maple Lane",615,247,16,ink,"HelveticaNeue-Medium")
        _=t("Nickname",476,472,15,muted)
        field("Mira_11",604,472,"昵称",.low,82,"昵称或账号标签后的文字")
        _=t("Internal ticket",476,512,15,muted)
        field("INC-17439",604,512,"构建或工单号",.low,12,"内部工单标识")
    }
    return (g.makeImage()!,marks)
}
