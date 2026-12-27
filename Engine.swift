import Foundation
import CoreGraphics
import ImageIO
import Vision
import CoreText

enum Risk: Int, CaseIterable {
    case high, medium, low
    var name: String { ["高风险","中风险","可选"][rawValue] }
}
struct Mark: Identifiable {
    let id = UUID()
    var type: String
    var risk: Risk
    var score: Int
    var reason: String
    var box: CGRect   // Top-left origin, always in source pixels
    var selected = true
    var manual = false
    var fixed = false
    var discovered = false
}
struct Scan {
    var marks: [Mark] = []
    var engine = ""
    var notes = [String]()
    var lines = 0
}
func decode(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          CGImageSourceGetCount(source) == 1,
          let p = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
          let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int,
          w>0,h>0,Double(w)*Double(h)<=40000000, max(w,h)<=18000 else {return nil}
    let options:[CFString:Any] = [kCGImageSourceCreateThumbnailFromImageAlways:true,
                                 kCGImageSourceCreateThumbnailWithTransform:true,
                                 kCGImageSourceThumbnailMaxPixelSize:max(w,h),
                                 kCGImageSourceShouldCacheImmediately:true]
    return CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary)
}
func png(_ image: CGImage) -> Data? {
    let out = NSMutableData()
    guard let dst = CGImageDestinationCreateWithData(out,"public.png" as CFString,1,nil) else { return nil }
    CGImageDestinationAddImage(dst,image,nil)
    return CGImageDestinationFinalize(dst) ? out as Data : nil
}
func bitmap(_ w:Int,_ h:Int)->CGContext? {
    CGContext(data:nil,width:w,height:h,bitsPerComponent:8,bytesPerRow:4*w,
              space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)
}
struct RGBColor: Equatable {
    let r, g, b: CGFloat
    func mixed(with other: RGBColor, amount: CGFloat) -> RGBColor {
        let t = max(0, min(1, amount))
        return RGBColor(
            r: r + (other.r - r) * t,
            g: g + (other.g - g) * t,
            b: b + (other.b - b) * t
        )
    }
    var luminance: CGFloat { 0.2126 * r + 0.7152 * g + 0.0722 * b }
}
// Derives an irreversible, background-matched mask strictly from pixels outside
// the redacted box (2–4 px perimeter ring median), never reading interior pixels.
struct MaskTone: Equatable {
    let base: RGBColor
    let fill: RGBColor
    static let fallback = MaskTone(base: RGBColor(r: 0.14, g: 0.16, b: 0.22))
    init(base: RGBColor) {
        self.base = base
        let light = base.luminance >= 0.38
        let target = light ? RGBColor(r: 0.12, g: 0.14, b: 0.20) : RGBColor(r: 0.94, g: 0.95, b: 0.99)
        self.fill = base.mixed(with: target, amount: light ? 0.07 : 0.085)
    }
    // Visual plate inset inside the full base wipe so stacked lines keep breathing room.
    static func plateInsets(for size: CGSize) -> (dx: CGFloat, dy: CGFloat) {
        guard size.width >= 10 && size.height >= 10 else { return (0, 0) }
        if size.width >= size.height * 1.4 {
            let dy = min(6, size.height * 0.16)
            let dx = min(2, size.width * 0.03)
            return (dx, dy)
        }
        let d = min(3, min(size.width, size.height) * 0.08)
        return (d, d)
    }
    static func plateRadius(for size: CGSize) -> CGFloat {
        max(0, min(6, min(size.width, size.height) * 0.30))
    }
    static func sample(for box: CGRect, from pixels: UnsafePointer<UInt8>, width: Int, height: Int, origin: CGPoint = .zero) -> MaskTone {
        guard width > 0, height > 0 else { return .fallback }
        let b = box.integral
        let minX = Int(b.minX - origin.x), maxX = Int(b.maxX - origin.x)
        let minY = Int(b.minY - origin.y), maxY = Int(b.maxY - origin.y)
        var rs = [UInt8](), gs = [UInt8](), bs = [UInt8]()
        func collect(inner: Int, outer: Int) {
            let x0 = max(0, minX - outer), x1 = min(width - 1, maxX - 1 + outer)
            let y0 = max(0, minY - outer), y1 = min(height - 1, maxY - 1 + outer)
            guard x0 <= x1, y0 <= y1 else { return }
            let span = max(1, (x1 - x0 + 1) + (y1 - y0 + 1))
            let step = max(1, span / 160)
            func record(_ x: Int, _ y: Int) {
                guard x >= 0, x < width, y >= 0, y < height else { return }
                if x >= minX && x < maxX && y >= minY && y < maxY { return }
                let i = (y * width + x) * 4
                rs.append(pixels[i]); gs.append(pixels[i + 1]); bs.append(pixels[i + 2])
            }
            for d in inner...outer {
                let topY = minY - d
                if topY >= 0 && topY < height {
                    for x in stride(from: x0, through: x1, by: step) { record(x, topY) }
                }
                let botY = maxY - 1 + d
                if botY >= 0 && botY < height {
                    for x in stride(from: x0, through: x1, by: step) { record(x, botY) }
                }
            }
            let sideY0 = max(0, minY), sideY1 = min(height - 1, maxY - 1)
            if sideY0 <= sideY1 {
                for d in inner...outer {
                    let leftX = minX - d
                    if leftX >= 0 && leftX < width {
                        for y in stride(from: sideY0, through: sideY1, by: step) { record(leftX, y) }
                    }
                    let rightX = maxX - 1 + d
                    if rightX >= 0 && rightX < width {
                        for y in stride(from: sideY0, through: sideY1, by: step) { record(rightX, y) }
                    }
                }
            }
        }
        collect(inner: 2, outer: 4)
        if rs.count < 8 { collect(inner: 1, outer: 1) }
        guard !rs.isEmpty else { return .fallback }
        rs.sort(); gs.sort(); bs.sort()
        let mid = rs.count / 2
        return MaskTone(base: RGBColor(r: CGFloat(rs[mid]) / 255, g: CGFloat(gs[mid]) / 255, b: CGFloat(bs[mid]) / 255))
    }
    static func sample(for box: CGRect, in image: CGImage) -> MaskTone {
        let frame = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let b = box.integral.intersection(frame)
        guard !b.isNull, b.width > 0, b.height > 0 else { return .fallback }
        let area = b.insetBy(dx: -4, dy: -4).integral.intersection(frame)
        let w = Int(area.width), h = Int(area.height)
        guard w > 0, h > 0, let crop = image.cropping(to: area),
              let ctx = bitmap(w, h), let raw = ctx.data else { return .fallback }
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        return withExtendedLifetime(ctx) {
            sample(for: b, from: raw.assumingMemoryBound(to: UInt8.self), width: w, height: h, origin: area.origin)
        }
    }
}
func render(_ image:CGImage,_ marks:[Mark])->CGImage? {
    let w=image.width, h=image.height
    guard let ctx=bitmap(w,h), let raw=ctx.data else {return nil}
    ctx.setFillColor(CGColor(gray:1,alpha:1))
    ctx.fill(CGRect(x:0,y:0,width:w,height:h))
    ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
    let active=marks.filter(\.selected)
    for m in active {
        let b=m.box.integral
        guard b.width>0,b.height>0 else {return nil}
    }
    let pixels=raw.assumingMemoryBound(to:UInt8.self)
    let items=active.map { ($0.box.integral, MaskTone.sample(for:$0.box,from:pixels,width:w,height:h)) }
    // Pass 1: Wipe every pixel inside every selected box with its background median
    // so corners never leak and adjacent masks never bite into each other's pills.
    ctx.setShouldAntialias(false)
    for (b,tone) in items {
        let rect=CGRect(x:b.minX,y:CGFloat(h)-b.maxY,width:b.width,height:b.height)
        ctx.setFillColor(red:tone.base.r,green:tone.base.g,blue:tone.base.b,alpha:1)
        ctx.fill(rect)
    }
    // Pass 2: Draw borderless, softly rounded plates with vertical breathing room.
    ctx.setShouldAntialias(true)
    for (b,tone) in items {
        let rect=CGRect(x:b.minX,y:CGFloat(h)-b.maxY,width:b.width,height:b.height)
        let pad=MaskTone.plateInsets(for:rect.size)
        let plate=rect.insetBy(dx:pad.dx,dy:pad.dy)
        let rad=MaskTone.plateRadius(for:plate.size)
        ctx.setFillColor(red:tone.fill.r,green:tone.fill.g,blue:tone.fill.b,alpha:1)
        if rad>0.5 {
            ctx.addPath(CGPath(roundedRect:plate,cornerWidth:rad,cornerHeight:rad,transform:nil))
            ctx.fillPath()
        } else {
            ctx.fill(plate)
        }
    }
    return ctx.makeImage()
}
struct Rule {
    let type:String, risk:Risk, points:Int, why:String, regex:NSRegularExpression
    init(_ t:String,_ level:Risk,_ pts:Int,_ why:String,_ pattern:String) {
        type=t; risk=level; points=pts; self.why=why
        regex=try! NSRegularExpression(pattern:pattern,options:[.caseInsensitive])
    }
}
struct Detector {
    let frame:CGRect
    var scan=Scan()
    init(_ image:CGImage) { frame=CGRect(x:0,y:0,width:image.width,height:image.height) }
    private var rows:[(String,CGRect)] = []
    // Region context is transient. No recognized strings go to the UI or logs.
    mutating func contextRegions() {
        defer {rows.removeAll()}
        let sorted=rows.sorted{$0.1.minY<$1.1.minY}
        // Vision can return a field label and the value as separate observations.
        // Only join nearby fragments on one baseline, never arbitrary columns.
        for (i,row) in sorted.enumerated() {
            let (label,rect)=row
            let key=label.trimmingCharacters(in:.whitespacesAndNewlines)
            guard key.range(of:#"^(?:(?:recipient|full name|billing name|beneficiary name|primary contact|account holder|phone|mobile|(?:aba |receiving bank )?routing(?: number)?|ssn|(?:shipping |home |billing )?address)[:：]?|(?:\+?1\s*)?\(\d{3}\))$"#,options:[.regularExpression,.caseInsensitive]) != nil else {continue}
            let neighbors=sorted.enumerated().filter{j,item in
                j != i && item.1.minX>=rect.maxX-2 && abs(item.1.midY-rect.midY)<max(rect.height,item.1.height)*0.55
            }.map(\.element).sorted{$0.1.minX<$1.1.minX}
            guard let (value,b)=neighbors.first, b.minX-rect.maxX<max(rect.height*7,rect.width*1.5) else{continue}
            if key.range(of:#"^(phone|mobile)"#,options:[.regularExpression,.caseInsensitive]) != nil &&
               value.range(of:#"^\+?1?\s*\(?\d{3}\)?\s*\d{3}[- .]\d{4}$"#,options:.regularExpression) != nil {
                add(Mark(type:"电话",risk:.medium,score:89,reason:"符合常见电话号码格式",box:b.insetBy(dx:-4,dy:-4)))
            } else if key.hasSuffix(")") && value.range(of:#"^\d{3}[- .]\d{4}$"#,options:.regularExpression) != nil {
                add(Mark(type:"电话",risk:.medium,score:89,reason:"符合常见电话号码格式",box:rect.union(b).insetBy(dx:-4,dy:-4)))
            } else if key.range(of:"name|holder|recipient|contact",options:[.caseInsensitive,.regularExpression]) != nil,
                      value.range(of:#"^\p{Lu}[\p{L}’'-]+(?: \p{Lu}[\p{L}’'-]+){1,3}$"#,options:.regularExpression) != nil {
                add(Mark(type:"姓名",risk:.medium,score:84,reason:"姓名标签后的内容",box:b.insetBy(dx:-4,dy:-4)))
            } else if key.lowercased().contains("routing") && value.range(of:#"^\d{9}$"#,options:.regularExpression) != nil {
                add(Mark(type:"长号码",risk:.high,score:92,reason:"可能包含证件或卡号，需确认",box:b.insetBy(dx:-4,dy:-4)))
            }
        }
        // A centered personal title above a timestamp in a portrait delivery chat.
        if frame.height>frame.width*1.25 && scan.marks.contains(where:{$0.type=="住址"}) &&
            sorted.contains(where:{$0.0.range(of:#"^\d{1,2}:\d\d\s*[AP]M$"#,options:.regularExpression) != nil}) {
            for (name,b) in sorted where b.midY<frame.height*0.15 && abs(b.midX-frame.midX)<frame.width*0.08 {
                if name.range(of:#"^\p{Lu}[\p{L}'’-]+(?: \p{Lu}[\p{L}'’-]+){1,2}$"#,options:.regularExpression) != nil &&
                    name.range(of:#"\b(?:Address|Details|Order|Payment|Receipt|Invoice|Shipping|Transaction|Tracking|Confirmation|Information|Account)\b"#,options:.regularExpression)==nil {
                    add(Mark(type:"姓名",risk:.medium,score:79,reason:"聊天顶部的联系人",box:b.insetBy(dx:-5,dy:-4)))
                }
            }
        }
        var block:CGRect?
        for (text,box) in sorted {
            let compact=text.replacingOccurrences(of:" ",with:"").uppercased()
            if compact.contains("BEGIN") && compact.contains("PRIVATEKEY") {block=box; continue}
            if let start=block {
                if compact.contains("END") && compact.contains("PRIVATEKEY") && box.minY-start.maxY < max(80,4*box.height) && abs(box.minX-start.minX)<max(45,box.height*3) {
                    add(Mark(type:"敏感字段",risk:.high,score:99,reason:"多行私钥",box:start.union(box).insetBy(dx:-5,dy:-4)))
                    block=nil;continue
                }
                if box.minY-start.maxY < max(50,3*box.height) && abs(box.minX-start.minX)<max(45,box.height*3) {
                    block=start.union(box)
                }
            }
        }
        // Recognize repeated cells under an address heading even if the OCR
        // engine misreads individual characters. Require corroborating columns.
        for (title,header) in sorted where title.hasSuffix("地址") && title.count<=10 {
            let headings=sorted.filter{abs($0.1.midY-header.midY)<header.height && $0.1.minX != header.minX}
            guard headings.contains(where:{$0.0.contains("手机") || $0.0.contains("电话") || $0.0.contains("证件") || $0.0.contains("邮箱")}) else {continue}
            let boundary=headings.map{$0.1.minX}.filter{$0>header.maxX}.min() ?? frame.maxX
            var cells=[CGRect]()
            for (_,cell) in sorted where cell.minY>header.maxY && cell.minX<boundary && cell.maxX<=boundary {
                let prior=cells.last ?? header
                if cell.minY>prior.maxY+3*max(header.height,prior.height) {break}
                if abs(header.minX-cell.minX)<header.height && cell.width>header.height*3 && cell.height<3*header.height {
                    cells.append(cell)
                }
            }
            if cells.count>=3 {
                for cell in cells {
                    add(Mark(type:"住址",risk:.medium,score:82,reason:"通讯地址列",box:cell.insetBy(dx:-4,dy:-3)))
                }
            }
        }
        for (line,box) in sorted {
            let compact=line.replacingOccurrences(of:" ",with:"")
            let otp=compact.range(of:#"(?:验证码|校验码|动态码|驗證碼|verificationcode|securitycode|logincode|passcode|OTP|one.timecode)(?:为|是|為|is)?[:：]?$"#,options:[.regularExpression,.caseInsensitive]) != nil
            let wrapped=compact.range(of:#"(?:Bearer|eyJ|https?://|(?:bot|api)token|cookie[:：])"#,options:[.regularExpression,.caseInsensitive]) != nil
            let address=scan.marks.contains {$0.type=="住址" && $0.box.intersects(box) && abs($0.box.midY-box.midY)<box.height*0.7}
            guard otp || wrapped || address else{continue}
            for (next,r) in sorted where r.midY>box.midY+box.height*0.65 && r.minY<box.maxY+max(box.height,r.height)*1.25 {
                let sameColumn=abs(r.minX-box.minX)<max(24,box.height*1.6)
                let indentedToken=wrapped && compact.lowercased().contains("bearer") && r.minX>box.minX && r.minX<box.midX
                guard sameColumn || indentedToken else {continue}
                let value=next.replacingOccurrences(of:" ",with:"")
                if otp && value.range(of:#"^\d{4,8}(?!\d)"#,options:.regularExpression) != nil {
                    let code=scan.marks.first{$0.type=="六位数" && r.contains(CGPoint(x:$0.box.midX,y:$0.box.midY)) && $0.box.minX<r.minX+r.height}?.box
                    add(Mark(type:"验证码",risk:.high,score:96,reason:"数字前有验证或登录标签",box:code ?? r.insetBy(dx:-4,dy:-4)))
                } else if wrapped && value.range(of:#"^(?:local_bind_addr|bind_address)=127\."#,options:[.caseInsensitive,.regularExpression]) == nil && value.range(of:#"^[A-Za-z0-9_/.@+=%,&?:;-]{15,}$"#,options:.regularExpression) != nil && value.contains(where:\.isNumber) {
                    add(Mark(type:"敏感字段",risk:.high,score:93,reason:"授权信息或服务密钥",box:r.insetBy(dx:-5,dy:-4)))
                } else if address && next.range(of:#"^\s*(?:[A-Z][a-z.'-]*\s*){1,5},?\s+[A-Z]{2}\s+\d{5}(?:-\d{4})?[.,]?\s*$"#,options:.regularExpression) != nil {
                    add(Mark(type:"住址",risk:.medium,score:86,reason:"地址标签或街道门牌",box:r.insetBy(dx:-5,dy:-4)))
                } else if address && !scan.marks.contains(where:{$0.type=="住址" && $0.box.contains(CGPoint(x:r.midX,y:r.midY))}) && value.range(of:#"^[\p{Han}\dA-Za-z-]{1,34}(号|室|栋|楼|街|座|单元)[\p{Han}\dA-Za-z-]{0,18}$"#,options:.regularExpression) != nil {
                    add(Mark(type:"住址",risk:.medium,score:82,reason:"地址标签或街道门牌",box:r.insetBy(dx:-5,dy:-4)))
                }
            }
        }
    }
    static let rules:[Rule] = [
        Rule("邮箱",.medium,94,"匹配邮箱格式",#"(?:smtp_user|contact_email)\s*=\s*([A-Z0-9_.+-]+@[A-Z0-9.-]+\.\s*[a-z]{2,})"#),
        Rule("长号码",.high,96,"可能包含证件或卡号，需确认",#"(?<![\d-])(\d{3}[-‐‑–—]\d{2}[-‐‑–—]\d{4})(?![\d-])"#),
        Rule("长号码",.high,91,"可能包含证件或卡号，需确认",#"\b(?:routing(?: number)?|(?:checking |deposit )?acct|account number|ssn)\s*[:#=]?\s*(\d{8,19})(?!\d)"#),
        Rule("敏感字段",.high,93,"授权信息或服务密钥",#"\b((?:[a-z]{2,12}_)?pat_[a-z0-9_-]{16,}|(?:whsec|rk_live)_[a-z0-9_-]{12,})"#),
        Rule("姓名",.medium,85,"姓名标签后的内容",#"^\s*name\s*[:：]\s*([\p{L}'’-]+(?:\s+[\p{L}'’-]+){1,3})\s*$"#),
        Rule("姓名",.medium,85,"姓名标签后的内容",#"\b(?:recipient(?: name)?|(?:full |legal |billing |beneficiary |contact )name|paid to|account holder)\s*[:：]?\s+([\p{L}][\p{L}'’.-]+(?:[ \t]+[\p{L}][\p{L}'’.-]+){1,3})(?=\s*$|[,，|(+\d])"#),
        Rule("住址",.medium,88,"地址标签或街道门牌",#"\b(?:address|destination|ship to|deliver to|apartment)\s*[:：]\s*(\d{1,6}\s+[A-Z][^\n|;]{3,94})"#),
        Rule("住址",.medium,87,"地址标签或街道门牌",#"(?<![\w.-])(\d{1,6}\s+(?:[A-Z0-9.'’-]{1,24}\s+){1,6}(?:St(?:reet)?|Ave(?:nue)?|Blvd|Rd|Road|Ln|Lane|Court|Ct|Dr(?:ive)?|Way|Pkwy|Terrace|Pl(?:ace)?|Highway|Hwy|Loop)\b\.?(?:[ ,]+(?:Apt\.?|Ste\.?|Suite|Unit|Dock|Floor|#)\s*[\w-]+)?(?:,\s*[A-Z.' -]{2,34},?\s+[A-Z]{2}\s+\d{5}(?:-\d{4})?)?)"#),
        Rule("电话",.medium,89,"符合常见电话号码格式",#"(?<![\d.])((?:[+＋]?1[\s.‐‑–—-]*)?[(（]\s*\d{3}\s*[)）}][\s.‐‑–—-]*\d{3}[\s.‐‑–—-]*\d{4})(?!\d)"#),
        Rule("敏感字段",.high,98,"授权信息或服务密钥",#"(?:\bBearer\s+|(?:authorization|cookie|(?:x[-_])?(?:admin|client|api)[- _]?key|api(?:v\d)?[ _-]?(?:token|key)|aws[ _-]?secret[ _-]?access[ _-]?key|(?:j?sessionid|_auth_sid)|(?:sentry[ _-]?)?dsn|(?:access|refresh|auth|admin)[ _-]?token|secret[ _-]?(?:id|key)|(?:access[ _-]?key[ _-]?(?:id|secret))|(?:signing|client|app|jwt)[ _-]?secret|(?:smtp|mysql|db)[ _-]?(?:pass|pwd)|(?:app|api|live|mch)[ _-]?key|(?:database|redis)[ _-]?url|fallbackpass|(?:private|refresh)[ _-]?token|令牌|口令|密钥)[ \t"'”]*[:：=][ \t]*)([^\r\n]{5,}?)(?=\s+(?:&&|\|\||-H\b)|[，。；]|$)"#),
        Rule("敏感字段",.high,96,"授权信息或服务密钥",#"((?:gh[pousr]_|github_pat_|sk[-_~](?:live|proj|ant)[-_~—]|xox[baprs]-|AKIA|eyJ[a-z0-9_-]{5,}\.|(?:postgres(?:ql)?|[rp]edis|mysql|mongodb)\s*:\s*//|https?\s*:\s*//[^\r\n<>]{0,1200}?[?&](?:\w+_)?(?:token|ticket|access_key|api_key|key|signature|sign|code|idcard)=|(?:^|\s)rt_[a-z0-9]{9,})[^\r\n，。；]{8,})"#),
        Rule("敏感字段",.high,94,"授权信息或服务密钥",#"(?<![0-9])(\d{7,12}\s*:\s*[a-z0-9_-]{18,}[a-z0-9_ -]{6,})"#),
        Rule("住址",.medium,88,"地址标签或街道门牌",#"([\p{Han}]{2,7}\s?(?:省|市|区|县)[\p{Han}0-9A-Z \]\|-]{2,44}(?:路|街|巷|弄|道|号|村|栋|座)[\p{Han}0-9A-Z \]\|-]{0,40})"#),
        Rule("住址",.medium,85,"地址标签或街道门牌",#"(?:地址|住址|住处|寄往|寄到|送至|寄至|居住地)\s*[:：]\s*([^，。；|\n]{6,90})"#),
        Rule("姓名",.low,70,"姓名标签后的内容",#"(?:收件人|寄件人|收货人|联系人|客户姓名|真实姓名|持卡人)\s*[:：;]\s*([\p{Han}·]{2,5})"#),
        Rule("本机路径",.medium,91,"路径中包含本机账户名",#"(?:[a-z]:\\Users\\)([^\\\s]+)"#),
        Rule("长号码",.high,87,"可能包含证件或卡号，需确认",#"(?:卡号|证件号|身份证|银行账号|付款账号|收款账号)\s*[:：]?\s*(\d{6,13}[a-z]{1,2}\d{3,9})(?!\d)"#),
        Rule("长号码",.high,81,"可能包含证件或卡号，需确认",#"(?<![A-Z0-9])([A-Z]{1,3}[\]\|]?\d{8,12}\s\d{5,8}[X]?)(?![A-Z0-9])"#),
        Rule("长号码",.high,85,"可能包含证件或卡号，需确认",#"(?<![\d.])(\d{8,13}[OoIlUSX]\d{3,9}[X]?|\d{20,32})(?![\d.])"#),
        Rule("长号码",.medium,82,"快递或交易编号",#"(?<![A-Z0-9])((?:SF|YT|JD|TXN|HD|TB|ZTO|STO)[0-9]{10,30})(?![0-9])"#),
        Rule("电话",.medium,77,"符合常见电话号码格式",#"(?<![A-Z0-9.+])((?:1[3-9]\d{2,7}[UOoIl]\d{2,7}|1[3-9]\d{10}))(?![A-Z0-9.])"#),
        Rule("验证码",.high,96,"数字前有验证或登录标签",#"(?:(?:verification|security|login|one.time|auth)\s*code|验证码(?:为|是)?|动态码|驗證碼|OTP|2FA|passcode)\s*(?:is\b)?\s*[:：=\-]?\s*(\d[\d -]{2,9}\d)\b"#),
        Rule("敏感字段",.high,93,"密码或密钥标签后的文字",#"(?:password|passwd|api[_ -]?key|access[_ -]?token|密码|密碼)\s*[:：=]?\s+(?!(?:before|after|please|should|and|from|with)\s+\w)([^\s]{3,})"#),
        Rule("敏感字段",.high,93,"敏感标签后的内容",#"(?:password|passwd|api[_ -]?key|access[_ -]?token|密码|密碼)\s*[:：=]\s*([^\s]{3,})"#),
        Rule("网址",.medium,84,"含网址前缀或常见域名",#"(?<![A-Z0-9._%+@＠-])((?:https?\s*[:：]\s*/\s*/\s*|www\.)[A-Z0-9\[][^\s<>\"“”。，；！？]*|(?:[A-Z0-9][A-Z0-9-]*\.)+(?:com|org|net|edu|gov|mil|co|cn|tw|hk|jp|uk|de|ca|us|io|ai|me|dev|app|cloud|info|xyz|site|link|gg|ly|cc|tv|tech|online|store|top|sh|so|re|local)(?![A-Z0-9_@＠-]|\.[A-Z0-9])(?::\d{1,5})?(?:[/?#][^\s<>\"“”。，；！？]*)?)"#),
        Rule("IP 地址",.medium,80,"符合 IPv4 地址格式",#"(?<![\d.])((?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?::\d{1,5})?)(?![\d.])"#),
        Rule("邮箱",.medium,95,"匹配邮箱格式",#"([A-Z0-9._%+\-]+\s*[@＠]\s*[A-Z0-9.\-]+\.[A-Z]{2,})"#),
        Rule("本机路径",.medium,91,"路径中包含本机账户名",#"(?:/Users/|/home/)([^/\s]+)"#),
        Rule("长号码",.high,80,"可能包含证件或卡号，需确认",#"(?<!\d)(\d(?:[ -]?\d){14,18}[X]?)(?!\d)"#),
        Rule("电话",.medium,89,"符合常见电话号码格式",#"(?<![\d.])((?:\+?86[ -]?)?1[3-9]\d{9}|(?:\+?1[ .-]?)?\(?\d{3}\)?[ .-]\d{3}[ .-]\d{4}|\+\d[\d -]{7,15}\d)(?!\d)"#),
        Rule("昵称",.low,82,"昵称或账号标签后的文字",#"(?:\b(?:username|user name|nickname|display name|handle|user id|account)|昵称|暱稱|用户名|用戶名|账号|帳號|微信号)\s*[:：=]\s*([@＠]?[\p{L}\p{N}_][\p{L}\p{N}_.\-]{0,63}(?: [\p{L}\p{N}_\-]{1,24})?(?=\s*$|[，,;；。]|$))"#),
        Rule("昵称",.low,79,"带 @ 的用户名",#"(?<![\p{L}\p{N}_@＠#.+%-])([@＠][\p{L}\p{N}_][\p{L}\p{N}_.\-]{0,62}[\p{L}\p{N}_])"#),
        Rule("昵称",.low,70,"聊天时间前的短名称",#"^\s*([\p{L}\p{N}_][\p{L}\p{N}_.\-]{1,39})\s+(?:(?:不到\s*)?\d{1,3}\s*(?:分钟|分鐘|秒|小时|小時)前|刚刚|\d{1,3}\s*(?:mins?|minutes?|hours?|seconds?)\s+ago|(?:today|yesterday)\s+at\s+\d{1,2}:\d{2}|(?:今天|昨天)\s*\d{1,2}:\d{2})\s*$"#),
        Rule("姓名",.low,65,"姓名标签后的内容",#"(?:\bfull name|姓名|\bname)\s*[:：]\s*([\p{L}]{2,20}(?: [\p{L}]{1,20})?)"#),
        Rule("构建或工单号",.low,12,"内部工单标识",#"(?:\b(?:internal\s+)?(?:ticket|issue)(?:\s+(?:id|number))?|工单号|工单编号)\s*[:#：=]?\s*((?:[A-Z]{2,12}-\d{2,12}|\d{3,12}))(?![A-Z0-9])"#),
        Rule("六位数",.low,38,"用途不明，可能是验证码",#"(?<!\d)(\d{6})(?!\d)"#)
    ]
    mutating func add(_ mark:Mark) {
        var m=mark; m.box=m.box.integral.intersection(frame)
        guard !m.box.isNull,m.box.width>1,m.box.height>1 else {return}
        // Multiple OCR passes may give differently sized fragments of one field.
        if let i=scan.marks.firstIndex(where:{old in
            guard m.type==old.type && old.risk==m.risk else{return false}
            let a=old.box.intersection(m.box)
            return a.width*a.height>0.65*min(old.box.width*old.box.height,m.box.width*m.box.height)
        }) {
            scan.marks[i].box=scan.marks[i].box.union(m.box)
            return
        }
        // Prefer the more protective of two near-identical detections.
        scan.marks.removeAll { old in
            guard old.risk.rawValue>m.risk.rawValue else{return false}
            let a=old.box.intersection(m.box)
            return a.width*a.height > 0.88*old.box.width*old.box.height
        }
        if scan.marks.contains(where:{ old in
            let a=old.box.intersection(m.box)
            return old.risk.rawValue<=m.risk.rawValue && a.width*a.height > 0.78 * min(m.box.width*m.box.height,old.box.width*old.box.height)
        }) {return}
        scan.marks.append(m)
    }
    mutating func parse(_ source:String, _ locate:(NSRange)->CGRect?) {
        // All substitutions preserve UTF-16 offsets used by Vision and Tesseract.
        let text=source.replacingOccurrences(of:"[‐‑‒–—−]",with:"-",options:.regularExpression)
        scan.lines+=1
        let ns=text as NSString
        if let rect=locate(NSRange(location:0,length:ns.length)), !rect.isNull, rows.count<3000 {
            rows.append((text,rect))
        }
        let joined=text.lowercased().replacingOccurrences(of:" ",with:"")
        // Ignore recognizable non-secret samples, not a blanket "demo" switch.
        let template=joined.range(of:#"^(?:database_url=)?[a-z]+://username:password@127\.[\d@.]+(?::\d+)?/\w+$|^support_email=user@example\.(?:com|net|org)$"#,options:.regularExpression) != nil
        let sensitiveURL=joined.contains("://") && joined.range(of:#"[?&](?:\w+_)?(?:token|ticket|access_key|api_key|key|sign|signature|code|idcard)="#,options:.regularExpression) != nil
        var emailMatched = false
        var urls=[NSRange]()
        for rule in Self.rules {
            for match in rule.regex.matches(in:text,range:NSRange(location:0,length:ns.length)) {
                var range=match.range(at:1)
                let value=ns.substring(with:range).lowercased()

                if rule.type=="IP 地址" && joined.range(of:#"^(?:local_bind_addr|bind_address)=127\.\d+\.\d+\.\d+:\d+$"#,options:.regularExpression) != nil {continue}
                if rule.type=="网址" && joined.range(of:#"^(?:api_base_url=)?https?://(?:docs|api)\.example\.(?:org|com|net)/[\w/-]+$"#,options:.regularExpression) != nil {continue}
                if rule.type=="邮箱" && joined.range(of:#"^demo_contact_email=[a-z0-9_.+-]+@example\.(?:com|org|net)$"#,options:.regularExpression) != nil {emailMatched=true;continue}
                if rule.type=="敏感字段", value.range(of:#"^[\s"“'<>]*(?:sk[_一—-])?x{6,}$|^["']?your[_-][a-z_-]*here$|^["']?\$\{[a-z_0-9]+\}["']?$"#,options:.regularExpression) != nil {continue}
                if template && (rule.type=="敏感字段" || rule.type=="邮箱" || rule.type=="IP 地址") {continue}
                if rule.type=="网址" && joined.contains("://localhost:") && joined.range(of:#"://localhost:\d+/[\w/]*\?state=demo_\w+$"#,options:.regularExpression) != nil {continue}
                if rule.type=="住址" && rule.points==88 && !value.contains(where:\.isNumber) && !value.contains("街道") {continue}
                if rule.type=="电话" && value.filter(\.isNumber).allSatisfy({$0=="0"}) {continue}
                if rule.type=="网址" {
                    if value.range(of:#"^https?://(?:[a-z]{2}\.)?wikipedia\.org/wiki/[^?#]+$"#,options:.regularExpression) != nil {continue}
                    if value.hasSuffix(".sh"), !value.contains("/"), (joined.contains("sh"+value) || joined.contains("sh_"+value)) {continue}
                    let prefix=ns.substring(to:range.location).trimmingCharacters(in:.whitespaces)
                    if prefix.hasSuffix("@") || prefix.hasSuffix("＠") {continue}
                    while range.length>0 && ".,;:!?)]}）】'".contains(ns.substring(with:NSRange(location:NSMaxRange(range)-1,length:1))) {range.length-=1}
                    urls.append(range)
                } else if urls.contains(where:{NSIntersectionRange($0,range).length==range.length}) {continue}
                if rule.type=="敏感字段", sensitiveURL, ns.range(of:"http",options:.caseInsensitive).location != NSNotFound {
                    range=NSUnionRange(range,ns.range(of:"http",options:.caseInsensitive))
                }
                guard let raw=locate(range),!raw.isNull else {continue}
                let dx=rule.type=="住址" ? max(3,raw.height*0.18) : max(3,raw.height*0.16)
                let dy=rule.type=="住址" ? max(4,raw.height*0.24) : max(3,raw.height*0.16)
                var m=Mark(type:rule.type,risk:rule.risk,score:rule.points,reason:rule.why,box:raw.insetBy(dx:-dx,dy:-dy))
                let before=ns.substring(to:range.location).lowercased().suffix(32)
                if rule.type=="六位数" && before.range(of:#"(build|版本|构建号|ticket|issue)\s*[:#：-]?\s*$"#,options:.regularExpression) != nil {
                    m.type="构建或工单号"; m.score=12; m.reason="标签表明它可能用于排查问题"
                }
                if rule.type=="邮箱" && (before.contains("support") || ns.substring(with:range).lowercased().hasPrefix("help@")) {
                    m.risk = .low; m.score=45; m.type="支持邮箱"; m.reason="可能是公开地址，请确认"
                }
                if rule.type == "邮箱" { emailMatched=true }
                add(m)
            }
        }
        if !emailMatched && !template && urls.isEmpty && text.range(of:#"[A-Za-z0-9._%-]{2,}[@＠][A-Za-z0-9.-]{2,}\."#,options:.regularExpression) != nil,
           let box=locate(NSRange(location:0,length:ns.length)) {
            add(Mark(type:"疑似邮箱",risk:.medium,score:71,reason:"邮箱样式不完整，暂标整行，请检查",box:box.insetBy(dx:-5,dy:-5)))
        }
    }
    func pixel(_ r:CGRect)->CGRect {
        CGRect(x:r.minX*frame.width,y:(1-r.maxY)*frame.height,width:r.width*frame.width,height:r.height*frame.height)
    }
    @discardableResult
    mutating func readTSV(_ tsv:String, scale:Int=1) -> Bool {
        var count=0, reliable=0
        var lines:[String:[(String,CGRect)]]=[:]
        for row in tsv.components(separatedBy:"\n") {
            let a=row.components(separatedBy:"\t")
            guard a.count>=12,a[0]=="5",!a[11].isEmpty,let x=Int(a[6]),let y=Int(a[7]),let w=Int(a[8]),let h=Int(a[9]) else {continue}
            count+=1
            if let confidence=Double(a[10]), confidence>=70 {reliable+=1}
            lines[a[1...4].joined(separator:"-"),default:[]].append((a[11],CGRect(x:x,y:y,width:w,height:h).applying(CGAffineTransform(scaleX:1/CGFloat(scale),y:1/CGFloat(scale)))))
        }
        for key in lines.keys.sorted() {
            var line="";var spans=[(NSRange,CGRect)]()
            func bounds(_ r:NSRange) -> CGRect {
                spans.filter{NSIntersectionRange($0.0,r).length>0}.reduce(CGRect.null){$0.union($1.1)}
            }
            for (word,box) in lines[key]!.sorted(by:{$0.1.minX<$1.1.minX}) {
                // Sparse OCR often groups unrelated columns in the same line.
                // Keep form labels paired with their values across a gutter.
                if let last=spans.last?.1,box.minX-last.maxX>3*max(last.height,box.height),
                   !((line.contains("://") || line.contains(" ://")) && box.minX-last.maxX<6*max(last.height,box.height)),
                   line.range(of:#"(?i)(?:recipient|routing(?: number)?|cookie|code|otp|2fa|build|version|ticket|ticket id|issue|工单号|工单编号|support|name|handle|account|password|passwd|key|token|验证码|姓名|昵称|密码|账号|版本|构建号)\s*[:：=]?\s*$"#,options:.regularExpression)==nil {
                    parse(line,bounds)
                    line="";spans=[]
                }
                if let last=spans.last?.1, !line.isEmpty {
                    let gap=box.minX-last.maxX
                    let han=(line.last?.isCJK == true && word.first?.isCJK == true)
                    if gap>max(last.height,box.height)*(han ? 0.95:0.24) {line+=" "}
                }
                spans.append((NSRange(location:line.utf16.count,length:word.utf16.count),box))
                line+=word
            }
            parse(line,bounds)
        }
        return count>0 && reliable*2>=count
    }
    static func tesseract(_ image:CGImage, englishOnly:Bool=false)->(String,Int,Bool)? {
        let folder=Bundle.main.resourceURL?.appendingPathComponent("tessdata")
        let mixed = !englishOnly && (folder.map{FileManager.default.fileExists(atPath:$0.appendingPathComponent("chi_sim.traineddata").path)} ?? false)
        guard let path=["/opt/homebrew/bin/tesseract","/usr/local/bin/tesseract"].first(where:{FileManager.default.isExecutableFile(atPath:$0)}) else{return nil}
        let (ocr,scale)=mixed ? textImage(image) : (image,1)
        guard let data=png(ocr) else{return nil}
        let p=Process(), input=Pipe(), output=Pipe()
        p.executableURL=URL(fileURLWithPath:path)
        p.arguments=mixed ? ["stdin","stdout","--tessdata-dir",folder!.path,"-l","chi_sim+eng","--psm","6","-c","tessedit_create_tsv=1"] : ["stdin","stdout","-l","eng","--psm","6","tsv"]
        p.standardInput=input; p.standardOutput=output; p.standardError=FileHandle.nullDevice
        do {try p.run()} catch {return nil}
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf:data)
            try? input.fileHandleForWriting.close()
        }
        let result=output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus==0, let tsv=String(data:result,encoding:.utf8) else {return nil}
        return (tsv,scale,mixed)
    }
    mutating func run(_ image:CGImage)->Scan {
        let text=VNRecognizeTextRequest()
        text.recognitionLevel = .accurate
        let supported=(try? text.supportedRecognitionLanguages()) ?? []
        text.recognitionLanguages=["zh-Hans","en-US"] + (supported.contains("ja-JP") ? ["ja-JP"] : [])
        text.usesLanguageCorrection=false
        do {
            try VNImageRequestHandler(cgImage:image).perform([text])
            scan.engine="Apple Vision"
            for row in text.results ?? [] {
                guard let top=row.topCandidates(1).first else {continue}
                let transform=self.pixel
                parse(top.string){range in
                    if let r=Range(range,in:top.string),let found=try? top.boundingBox(for:r) {return transform(found.boundingBox)}
                    return transform(row.boundingBox)
                }
            }
        } catch {
            if let data=Self.tesseract(image) {
                scan.engine=data.2 ? "Tesseract · 中英" : "Tesseract · 英文"
                let reliable=readTSV(data.0,scale:data.1)
                // Low resolution and badly segmented text can do better on the
                // original. Preserve positive findings from either pass.
                let small=min(image.width,image.height)<=600 && scan.marks.filter({$0.risk == .high}).count<2
                let sparse = !reliable && !scan.marks.contains{$0.risk != .low}
                if data.2 && (small || sparse),
                   let original=Self.tesseract(image,englishOnly:true) {
                    readTSV(original.0)
                }
            } else {scan.engine="手动模式";scan.notes.append("文字识别失败")}
        }
        contextRegions()
        if scan.lines==0 && scan.engine != "手动模式" {scan.notes.append("未读到文字")}
        let face=VNDetectFaceRectanglesRequest()
        do {
            try VNImageRequestHandler(cgImage:image).perform([face])
            for obs in face.results ?? [] {
                let r=pixel(obs.boundingBox)
                add(Mark(type:"人脸",risk:.low,score:78,reason:"Vision 检测到面部区域",box:r.insetBy(dx:-r.width*0.18,dy:-r.height*0.25)))
            }
        } catch {scan.notes.append("人脸未检查")}
        let qr=VNDetectBarcodesRequest()
        qr.symbologies=[.qr]
        do {
            try VNImageRequestHandler(cgImage:image).perform([qr])
            for obs in qr.results ?? [] {
                add(Mark(type:"二维码",risk:.medium,score:82,reason:"可能指向私人内容",box:pixel(obs.boundingBox).insetBy(dx:-5,dy:-5)))
            }
        } catch {scan.notes.append("二维码未检查")}
        if scan.lines>0 {detectChat(image)}
        return scan
    }
}

private extension Character {
    var isCJK:Bool {unicodeScalars.first.map{(0x3400...0x9fff).contains($0.value)} ?? false}
}


extension Detector {
    // Prepare only the OCR input. Never resample the user's image for output.
    static func textImage(_ image:CGImage)->(CGImage,Int) {
        let w=image.width,h=image.height
        guard w*h<=7_000_000, min(w,h)>30, let ctx=bitmap(w,h),let raw=ctx.data else{return (image,1)}
        ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
        let data=raw.assumingMemoryBound(to:UInt8.self)
        var integral=[Int](repeating:0,count:(w+1)*(h+1))
        for y in 0..<h {
            var sum=0
            for x in 0..<w {
                let i=(y*w+x)*4
                let value=(Int(data[i])*3 + Int(data[i+1])*6 + Int(data[i+2]))/10
                data[i]=UInt8(value)
                sum+=value
                integral[(y+1)*(w+1)+x+1]=integral[y*(w+1)+x+1]+sum
            }
        }
        // Flatten light and dark backgrounds independently, fading pale table rules.
        for y in 0..<h {
            let a=max(0,y-14),b=min(h,y+15)
            for x in 0..<w {
                let i=y*w+x,l=max(x-14,0),r=min(x+15,w)
                let sum=integral[b*(w+1)+r]-integral[a*(w+1)+r]-integral[b*(w+1)+l]+integral[a*(w+1)+l]
                let bg=sum/((r-l)*(b-a))
                let contrast=bg>115 ? bg-Int(data[4*i]) : Int(data[4*i])-bg
                let v=UInt8(clamping:351-contrast*3)
                data[4*i]=v;data[4*i+1]=v;data[4*i+2]=v;data[4*i+3]=255
            }
        }
        // Thin rules in tables cause whole rows to be discarded by Tesseract.
        func eraseRules(_ rows:Int,_ columns:Int,_ step:Int,_ stride:Int) {
            for row in 0..<rows {
                var length=0
                for col in 0...columns {
                    if col<columns && data[4*(row*step+col*stride)]<242 {length+=1;continue}
                    if length>=max(62,columns/12) {
                        for j in col-length..<col {
                            let pos=4*(row*step+j*stride)
                            data[pos]=255;data[pos+1]=255;data[pos+2]=255
                        }
                    }
                    length=0
                }
            }
        }
        eraseRules(h,w,w,1)
        eraseRules(w,h,1,w)
        guard let flat=ctx.makeImage() else{return (image,1)}
        guard w*h<=2_200_000,let bigger=bitmap(2*w,2*h) else{return(flat,1)}
        bigger.interpolationQuality = .high
        bigger.draw(flat,in:CGRect(x:0,y:0,width:2*w,height:2*h))
        if let scaled=bigger.makeImage(){return (scaled,2)}
        return (flat,1)
    }
}
