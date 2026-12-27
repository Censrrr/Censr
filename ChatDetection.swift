import CoreGraphics
import Foundation

// Work on a bounded copy. Only coordinates survive the scan. In particular, the
// shapes of the characters can locate a label even if OCR misreads its script.
private struct ChatLayout {
    let pixels: UnsafePointer<UInt8>
    let w, h: Int
    struct Row {
        let icon, label: CGRect
        var repeated=false
        func aligned(with other:Row) -> Bool {
            let distance=abs(other.icon.midY-icon.midY)
            return distance>icon.width*0.86 && distance<icon.width*6 &&
                abs(other.icon.midX-icon.midX)<icon.width*0.23 && abs(other.icon.width-icon.width)<icon.width*0.25
        }
    }

    @inline(__always) func contrast(_ a:Int, _ b:Int) -> Int {
        abs(Int(pixels[a])-Int(pixels[b])) + abs(Int(pixels[a+1])-Int(pixels[b+1])) + abs(Int(pixels[a+2])-Int(pixels[b+2]))
    }
    @inline(__always) func offset(_ x:Int,_ y:Int) -> Int { (y*w+x)*4 }

    // A filled circular or square silhouette on a flat background. Permit a status
    // badge and some image pixels which blend into the surrounding color.
    static let ring = (0..<24).map { i -> (Double, Double) in
        let a=Double(i) * .pi / 12
        return (cos(a),sin(a))
    }
    func outline(_ x:Int, _ y:Int, _ r:Int, _ bg:Int, square:Bool=false) -> Int {
        var missed=0
        for (a,b) in Self.ring {
            let divisor = square ? max(abs(a),abs(b)) : 1
            let dx=a/divisor, dy=b/divisor
            func sample(_ radius:Int) -> Int {
                offset(x+Int((dx*Double(radius)).rounded()), y+Int((dy*Double(radius)).rounded()))
            }
            if contrast(bg,sample(r+2))>18 || contrast(bg,sample(r-2))<24 {
                missed += 1
                if missed>5 {return 0}
            }
        }
        return 24-missed
    }

    // Bound the first text run beside the icon, stopping before the message
    // below or a separated time label. Distances scale with the avatar.
    func label(_ x:Int, _ y:Int, _ r:Int, _ bg:Int) -> CGRect? {
        let left=x+r+max(2,r/4), right=min(w,x+16*r)
        guard left<right else {return nil}
        var first=right, last=left, top=h, bottom=0
        // Find the upper line before measuring its length. Centered labels
        // can contain larger gaps between characters than a small timestamp.
        let upper=y-r*9/10
        var start=h, end=0
        for j in upper...(y+r*4/5) {
            let ink=(left..<min(right,x+4*r)).contains {contrast(bg,offset($0,j))>105}
            if ink {start=min(start,j);end=j}
            if start<h && j-end>max(1,r/8) {break}
        }
        guard start<end, start<=y+r/4 else {return nil}
        let centered=(start+end)/2 >= y-r/5
        let gap=max(4,Int(Double(r)*(centered ? 0.60:0.36)))
        for i in left..<right {
            if first==right ? (i>x+3*r) : (i-last>gap) {break}
            for j in max(upper,start-1)...min(y+r,end+1) where contrast(bg,offset(i,j))>105 {
                first=min(i,first); last=i
                top=min(top,j); bottom=max(bottom,j)
            }
        }
        guard last-first>=r, last<right-1, bottom-top>=r/3, bottom-top<=r*5/4 else {return nil}
        return CGRect(x:first,y:top,width:last-first+1,height:bottom-top+1)
    }

    // A composer or a cropped screenshot may obscure the lower half of
    // another occurrence. Require BOTH a matching name and upper icon.
    func repeats(of row:Row, excluding rows:[Row]) -> [Row] {
        let d=Int(row.icon.width)
        let name=row.label, upper=CGRect(x:row.icon.minX,y:row.icon.minY,width:row.icon.width,height:row.icon.height/2)
        guard name.midY<row.icon.midY, name.width>=row.icon.width else {return []}
        func matches(_ rect:CGRect, _ dy:Int) -> Bool {
            let step=max(1,Int(rect.width)/24)
            var sum=0, count=0, foreground=0, matched=0
            let bg=offset(Int(row.icon.minX)-2,Int(row.icon.midY))
            for j in stride(from:Int(rect.minY),to:Int(rect.maxY),by:max(1,Int(rect.height)/7)) {
                for i in stride(from:Int(rect.minX),to:Int(rect.maxX),by:step) {
                    let source=offset(i,j), target=offset(i,j+dy)
                    let delta=contrast(source,target)
                    if contrast(bg,source)>24 {
                        foreground += 1
                        if delta<120 && contrast(bg,target)>24 {matched += 1}
                    }
                    sum += min(240,delta)
                    count += 1
                }
            }
            return sum<50*count && matched*2>foreground
        }
        var found=[Row]()
        let start=max(-6*d,-Int(row.icon.minY)), end=min(6*d,h-Int(max(upper.maxY,name.maxY)))
        for dy in start...end where abs(dy)>=d {
            let icon=row.icon.offsetBy(dx:0,dy:CGFloat(dy))
            guard !rows.contains(where:{$0.icon.contains(CGPoint(x:icon.midX,y:icon.midY))}),
                  !found.contains(where:{abs($0.icon.midY-icon.midY)<CGFloat(d)}),
                  matches(upper,dy),matches(name,dy) else {continue}
            found.append(Row(icon:icon,label:name.offsetBy(dx:0,dy:CGFloat(dy)),repeated:true))
        }
        return found
    }

    func rows() -> [Row] {
        guard w>40, h>30 else {return []}
        var rows=[Row]()
        for y in stride(from:12,to:h-12,by:2) {
            var edge=3
            while edge<w-26 {
                defer {edge+=1}
                let bg=offset(edge-2,y)
                guard contrast(bg,bg+12)>24, contrast(bg,bg-4)<10,
                      contrast(bg,offset(edge-2,y-4))<12,
                      contrast(bg,offset(edge+1,y-3))>20 else {continue}
                var best=0, radius=0
                for r in 9...min(60,y-3,h-y-3,(w-edge-4)/2) {
                    let x=edge+r
                    guard contrast(bg,offset(x+r+2,y))<18,contrast(bg,offset(x+r-2,y))>20,
                          contrast(bg,offset(x,y-r-2))<18,contrast(bg,offset(x,y-r+2))>20,
                          contrast(bg,offset(x,y+r-2))>20 else {continue}
                    var score=outline(x,y,r,bg)
                    if score==0 {score=outline(x,y,r,bg,square:true)}
                    if score>best {best=score; radius=r}
                }
                guard radius>0 else {continue}
                let x=edge+radius, r=radius
                edge += r*2
                guard !rows.suffix(32).contains(where:{$0.icon.contains(CGPoint(x:x,y:y))}),
                      let label=label(x,y,r,bg) else {continue}
                rows.append(Row(icon:CGRect(x:x-r,y:y-r,width:2*r,height:2*r),label:label))
            }
        }
        let originals=rows
        for row in originals where originals.contains(where:row.aligned) {
            rows += repeats(of:row,excluding:rows)
        }
        return rows.sorted {$0.label.minY<$1.label.minY}
    }
}

extension Detector {
    mutating func detectChat(_ image:CGImage) {
        let scale=min(1,2400/max(frame.width,frame.height))
        let w=Int(frame.width*scale), h=Int(frame.height*scale)
        guard w>40, h>30, let ctx=bitmap(w,h), let data=ctx.data else {return}
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let layout=ChatLayout(pixels:data.assumingMemoryBound(to:UInt8.self),w:w,h:h)
        let rows=withExtendedLifetime(ctx){layout.rows()}
        let transform=CGAffineTransform(scaleX:frame.width/CGFloat(w),y:frame.height/CGFloat(h))
        for row in rows {
            let aligned=rows.contains(where:row.aligned)
            let name=row.label.applying(transform)
            let avatar=row.icon.applying(transform)
            let pad=max(4,name.height*0.20)
            let margin=max(4,avatar.width*0.10)
            let occluded=scan.marks.contains {$0.type != "昵称" && $0.box.intersects(name)}
            guard aligned || (rows.count>=4 && name.width>avatar.width*1.7 && !occluded) else {continue}
            let why=row.repeated ? "同列重复出现的头像和文字" : (aligned ? "同列头像旁的短文本" : "疑似头像旁的短文本")
            add(Mark(type:"昵称",risk:.low,score:aligned ? 76:58,reason:why,box:name.insetBy(dx:-pad,dy:-pad)))
            add(Mark(type:"头像",risk:.low,score:62,reason:row.repeated ? why : "短文本旁的圆形或方形图案",box:avatar.insetBy(dx:-margin,dy:-margin)))
        }
    }
}
