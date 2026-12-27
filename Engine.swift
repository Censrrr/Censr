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
func render(_ image:CGImage,_ marks:[Mark])->CGImage? {
    let w=image.width, h=image.height
    guard let ctx=bitmap(w,h) else {return nil}
    ctx.setFillColor(CGColor(gray:1,alpha:1))
    ctx.fill(CGRect(x:0,y:0,width:w,height:h))
    ctx.draw(image,in:CGRect(x:0,y:0,width:w,height:h))
    ctx.setShouldAntialias(false)
    ctx.setFillColor(red:0.09,green:0.105,blue:0.16,alpha:1)
    for m in marks where m.selected {
        let b=m.box.integral
        guard b.width>0,b.height>0 else {return nil}
        ctx.fill(CGRect(x:b.minX,y:CGFloat(h)-b.maxY,width:b.width,height:b.height))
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
    static let rules:[Rule] = [
        Rule("验证码",.high,96,"数字前有验证或登录标签",#"(?:(?:verification|security|login|one.time|auth)\s*code|验证码|动态码|驗證碼|OTP|2FA|passcode)\s*[:：=\-]?\s*(\d[\d -]{2,9}\d)\b"#),
        Rule("敏感字段",.high,93,"密码或密钥标签后的文字",#"(?:password|passwd|api[_ -]?key|access[_ -]?token|密码|密碼)\s*[:：=]?\s+([^\s]{3,})"#),
        Rule("敏感字段",.high,93,"敏感标签后的内容",#"(?:password|passwd|api[_ -]?key|access[_ -]?token|密码|密碼)\s*[:：=]\s*([^\s]{3,})"#),
        Rule("网址",.medium,84,"含网址前缀或常见域名",#"(?<![A-Z0-9._%+@＠-])((?:https?\s*[:：]\s*/\s*/\s*|www\.)[A-Z0-9\[][^\s<>\"“”。，；！？]*|(?:[A-Z0-9][A-Z0-9-]*\.)+(?:com|org|net|edu|gov|mil|co|cn|tw|hk|jp|uk|de|ca|us|io|ai|me|dev|app|cloud|info|xyz|site|link|gg|ly|cc|tv|tech|online|store|top|sh|so|re|local)(?![A-Z0-9_@＠-]|\.[A-Z0-9])(?::\d{1,5})?(?:[/?#][^\s<>\"“”。，；！？]*)?)"#),
        Rule("IP 地址",.medium,80,"符合 IPv4 地址格式",#"(?<![\d.])((?:(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)\.){3}(?:25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)(?::\d{1,5})?)(?![\d.])"#),
        Rule("邮箱",.medium,95,"匹配邮箱格式",#"([A-Z0-9._%+\-]+\s*[@＠]\s*[A-Z0-9.\-]+\.[A-Z]{2,})"#),
        Rule("本机路径",.medium,91,"路径中包含本机账户名",#"(?:/Users/|/home/)([^/\s]+)"#),
        Rule("长号码",.high,80,"可能包含证件或卡号，需确认",#"(?<!\d)(\d(?:[ -]?\d){14,18}[X]?)(?!\d)"#),
        Rule("电话",.medium,89,"符合常见电话号码格式",#"(?<![\d.])((?:\+?86[ -]?)?1[3-9]\d{9}|(?:\+?1[ .-]?)?\(?\d{3}\)?[ .-]\d{3}[ .-]\d{4}|\+\d[\d -]{7,15}\d)(?!\d)"#),
        Rule("昵称",.low,82,"昵称或账号标签后的文字",#"(?:\b(?:username|user name|nickname|display name|handle|user id|account)|昵称|暱稱|用户名|用戶名|账号|帳號|微信号)\s*[:：=]\s*([@＠]?[\p{L}\p{N}_][\p{L}\p{N}_.\-]{0,63}(?: [\p{L}\p{N}_\-]{1,24})?(?=\s*$|[，,;；。]|$))"#),
        Rule("昵称",.low,79,"带 @ 的用户名",#"(?<![\p{L}\p{N}_@＠.+%-])([@＠][\p{L}\p{N}_][\p{L}\p{N}_.\-]{0,62}[\p{L}\p{N}_])"#),
        Rule("昵称",.low,70,"聊天时间前的短名称",#"^\s*([\p{L}\p{N}_][\p{L}\p{N}_.\-]{1,39})\s+(?:(?:不到\s*)?\d{1,3}\s*(?:分钟|分鐘|秒|小时|小時)前|刚刚|\d{1,3}\s*(?:mins?|minutes?|hours?|seconds?)\s+ago|(?:today|yesterday)\s+at\s+\d{1,2}:\d{2}|(?:今天|昨天)\s*\d{1,2}:\d{2})\s*$"#),
        Rule("姓名",.low,65,"姓名标签后的内容",#"(?:\bfull name|姓名|\bname)\s*[:：]\s*([\p{L}]{2,20}(?: [\p{L}]{1,20})?)"#),
        Rule("构建或工单号",.low,12,"内部工单标识",#"(?:\b(?:internal\s+)?(?:ticket|issue)(?:\s+(?:id|number))?|工单号|工单编号)\s*[:#：=]?\s*((?:[A-Z]{2,12}-\d{2,12}|\d{3,12}))(?![A-Z0-9])"#),
        Rule("六位数",.low,38,"用途不明，可能是验证码",#"(?<!\d)(\d{6})(?!\d)"#)
    ]
    mutating func add(_ mark:Mark) {
        var m=mark; m.box=m.box.integral.intersection(frame)
        guard !m.box.isNull,m.box.width>1,m.box.height>1 else {return}
        if scan.marks.contains(where:{ old in
            let a=old.box.intersection(m.box)
            return old.risk.rawValue<=m.risk.rawValue && a.width*a.height > 0.78 * min(m.box.width*m.box.height,old.box.width*old.box.height)
        }) {return}
        scan.marks.append(m)
    }
    mutating func parse(_ text:String, _ locate:(NSRange)->CGRect?) {
        scan.lines+=1
        let ns=text as NSString
        var emailMatched = false
        var urls=[NSRange]()
        for rule in Self.rules {
            for match in rule.regex.matches(in:text,range:NSRange(location:0,length:ns.length)) {
                var range=match.range(at:1)
                if rule.type=="网址" {
                    let prefix=ns.substring(to:range.location).trimmingCharacters(in:.whitespaces)
                    if prefix.hasSuffix("@") || prefix.hasSuffix("＠") {continue}
                    while range.length>0 && ".,;:!?)]}）】'".contains(ns.substring(with:NSRange(location:NSMaxRange(range)-1,length:1))) {range.length-=1}
                    urls.append(range)
                } else if urls.contains(where:{NSIntersectionRange($0,range).length==range.length}) {continue}
                guard let raw=locate(range),!raw.isNull else {continue}
                let margin=max(3,raw.height*0.16)
                var m=Mark(type:rule.type,risk:rule.risk,score:rule.points,reason:rule.why,box:raw.insetBy(dx:-margin,dy:-margin))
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
        if !emailMatched && urls.isEmpty && text.range(of:#"[A-Za-z0-9._%-][@＠]"#,options:.regularExpression) != nil,
           let box=locate(NSRange(location:0,length:ns.length)) {
            add(Mark(type:"疑似邮箱",risk:.medium,score:71,reason:"邮箱样式不完整，暂标整行，请检查",box:box.insetBy(dx:-5,dy:-5)))
        }
    }
    func pixel(_ r:CGRect)->CGRect {
        CGRect(x:r.minX*frame.width,y:(1-r.maxY)*frame.height,width:r.width*frame.width,height:r.height*frame.height)
    }
    mutating func readTSV(_ tsv:String) {
        var lines:[String:[(String,CGRect)]]=[:]
        for row in tsv.components(separatedBy:"\n") {
            let a=row.components(separatedBy:"\t")
            guard a.count>=12,a[0]=="5",!a[11].isEmpty,let x=Int(a[6]),let y=Int(a[7]),let w=Int(a[8]),let h=Int(a[9]) else {continue}
            lines[a[1...4].joined(separator:"-"),default:[]].append((a[11],CGRect(x:x,y:y,width:w,height:h)))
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
                   line.range(of:#"(?i)(?:code|otp|2fa|build|version|ticket|ticket id|issue|工单号|工单编号|support|name|handle|account|password|passwd|key|token|验证码|姓名|昵称|密码|账号|版本|构建号)\s*[:：=]?\s*$"#,options:.regularExpression)==nil {
                    parse(line,bounds)
                    line="";spans=[]
                }
                if !line.isEmpty {line+=" "}
                spans.append((NSRange(location:line.utf16.count,length:word.utf16.count),box))
                line+=word
            }
            parse(line,bounds)
        }
    }
    static func tesseract(_ image:CGImage)->String? {
        guard let path=["/opt/homebrew/bin/tesseract","/usr/local/bin/tesseract"].first(where:{FileManager.default.isExecutableFile(atPath:$0)}),let data=png(image) else{return nil}
        let p=Process(), input=Pipe(), output=Pipe()
        p.executableURL=URL(fileURLWithPath:path)
        p.arguments=["stdin","stdout","-l","eng","--psm","6","tsv"]
        p.standardInput=input; p.standardOutput=output; p.standardError=FileHandle.nullDevice
        do {try p.run()} catch {return nil}
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf:data)
            try? input.fileHandleForWriting.close()
        }
        let result=output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus==0 ? String(data:result,encoding:.utf8) : nil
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
                scan.engine="Tesseract · 英文";readTSV(data)
            } else {scan.engine="手动模式";scan.notes.append("文字识别失败")}
        }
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
