import Foundation
import CoreGraphics
func check(_ value:Bool,_ message:String){
    precondition(value,message); print("PASS",message)
}
let (img,fixture)=sample()
var detector=Detector(img)
let result=detector.run(img)
print(result.engine,result.notes,result.marks.map{$0.type}); fflush(stdout)
check(result.marks.contains{$0.type=="验证码" && $0.risk == .high},"verification code")
check(result.marks.contains{$0.type=="构建或工单号" && $0.risk == .low},"build")
let w=Workspace()
w.limits=[20,60,90];w.policy=[:];w.defaults()
check(w.chosen==5,"default recommendations")
w.toggle(w.marks[0].id)
check(w.chosen==4 && w.marks[0].fixed,"per-item override")
w.limits=[0,0,0];w.defaults()
check(w.chosen==6 && !w.marks[0].selected,"retain manual choice")
w.undo()
check(w.chosen==5,"undo")
w.manual(CGRect(x:3,y:4,width:41,height:30))
check(w.chosen==6,"manual rectangle")
let processed=render(img,w.marks)!
let saved=png(processed)!
let restored=decode(saved)!
check(restored.width==1600 && restored.height==1120,"pixel dimensions")
let ctx=bitmap(1600,1120)!
ctx.draw(restored,in:CGRect(x:0,y:0,width:1600,height:1120))
let bytes=ctx.data!.assumingMemoryBound(to:UInt8.self)
for m in w.marks where m.selected {
    let b=m.box.integral
    let tone=MaskTone.sample(for:b,in:img)
    let pad=MaskTone.plateInsets(for:b.size)
    let fr=Int((tone.fill.r*255).rounded()), fg=Int((tone.fill.g*255).rounded()), fb=Int((tone.fill.b*255).rounded())
    let x0=Int((b.minX+pad.dx).rounded(.up))+4, x1=Int((b.maxX-pad.dx).rounded(.down))-4
    let y0=Int((b.minY+pad.dy).rounded(.up))+4, y1=Int((b.maxY-pad.dy).rounded(.down))-4
    for y in Int(b.minY)..<Int(b.maxY) {
        for x in Int(b.minX)..<Int(b.maxX) {
            let i=(y*1600+x)*4
            if bytes[i+3] != 255 {print("transparent",x,y,bytes[i+3]);exit(2)}
            if x>=x0 && x<x1 && y>=y0 && y<y1 && !(abs(Int(bytes[i])-fr)<=1 && abs(Int(bytes[i+1])-fg)<=1 && abs(Int(bytes[i+2])-fb)<=1) {
                print("mismatch",x,y,bytes[i],bytes[i+1],bytes[i+2],fr,fg,fb);exit(2)
            }
        }
    }
}
print("PASS all selected pixel regions are opaque adaptive masks matching top-left coordinates")
let id=w.marks.last!.id
w.adjust(id,4)
check(w.marks.last!.box.width>41,"adjust mark")
w.undo()
w.remove(id)
check(w.chosen==5 && w.marks.count==7,"remove manual region")
w.undo()
check(w.chosen==6,"undo removal")
let noManual=Array(w.marks.dropLast())
let final=render(img,noManual)!
var recheck=Detector(final)
let after=recheck.run(final)
print("after",after.marks.map{$0.type})
check(!after.marks.contains{$0.type=="验证码" || $0.type=="电话"},"check rendered screenshot")
if CommandLine.arguments.count>1 {
    let path=URL(fileURLWithPath:CommandLine.arguments[1])
    try! png(img)!.write(to:path.appendingPathComponent("Example.png"))
    try! png(final)!.write(to:path.appendingPathComponent("Protected.png"))
    try! JSONSerialization.data(withJSONObject:noManual.map{["x":Int($0.box.minX),"y":Int($0.box.minY),"w":Int($0.box.width),"h":Int($0.box.height),"type":$0.type,"risk":$0.risk.rawValue,"score":$0.score,"reason":$0.reason] as [String:Any]}).write(to:path.appendingPathComponent("fixture.json"))
}

// Use private defaults so tests never alter an existing Censr installation.
func verifyLanguages() {
    let suiteName="dev.censr.tests."+UUID().uuidString
    let prefs=UserDefaults(suiteName:suiteName)!
    defer {prefs.removePersistentDomain(forName:suiteName)}
    let root=URL(fileURLWithPath:FileManager.default.currentDirectoryPath,isDirectory:true)
    check(Language.system.resolved(["zh-Hans-CN","en-US"]) == .chinese,"Chinese locale")
    check(Language.system.resolved(["en-GB","zh-Hans"]) == .english,"English locale")
    check(Language.system.resolved(["fr"]) == .english,"English fallback")
    let w=Workspace(preferences:prefs,resourceRoot:root)
    w.selectLanguage(.chinese)
    w.limits=[20,60,90];w.policy=["邮箱":2];w.defaults()
    w.toggle(w.marks[1].id)
    w.manual(CGRect(x:10,y:20,width:50,height:50))
    let ids=w.marks.map{$0.id},selected=w.marks.map{$0.selected}
    let before=w.history.count
    check(w.tr("复制")=="复制" && w.tr("复查发现 %ld 个中高风险候选",2)=="复查发现 2 个中高风险候选","Simplified Chinese text and numbers")
    w.selectLanguage(.english)
    check(w.tr("复制")=="Copy" && w.tr.category("复查 · 电话")=="Review · Phone","English and dynamic review category")
    check(w.tr("遮挡全部%@",w.tr("高风险"))=="Redact all · High risk","group label")
    check(w.tr.hint(w.marks[1]).contains("Score 96"),"English score and manual override")
    check(w.tr.notes(["人脸未检查","二维码未检查"])=="Faces not checked · QR codes not checked","English scan warnings")
    check(w.marks.map{$0.id}==ids && w.marks.map{$0.selected}==selected && w.history.count==before && w.policy["邮箱"]==2,"edits, rules and history unaffected")
    check(Workspace(preferences:prefs,resourceRoot:root).language == .english,"persistent language")
    w.selectLanguage(.chinese)
    w.undo()
    check(w.chosen==2 && w.marks.count==7,"undo after switching languages")
    let en=Translations(.english,root:root)
    for m in w.marks+result.marks {
        check(en.category(m.type) != m.type && en(m.reason) != m.reason,"localized category and reason for "+m.type)
    }
}
verifyLanguages()

func checkChatDetection() {
    let en=Translations(.english,root:URL(fileURLWithPath:FileManager.default.currentDirectoryPath))
    func parse(_ text:String) -> [Mark] {
        var d=Detector(img)
        d.parse(text){r in CGRect(x:20+r.location*10,y:24,width:r.length*10,height:18)}
        for m in d.scan.marks {
            precondition(en(m.type) != m.type && en(m.reason) != m.reason)
        }
        return d.scan.marks
    }
    let address="https://host.123456.xyz:8443/path/picture.png?q=789012"
    let url=parse("Visit "+address+".")
    check(url.map{$0.type}==["网址"] && url[0].box.maxX==CGFloat(83+address.count*10),"full URL including path and query, no nested number")
    check(parse("site.example.dev/profile").map{$0.type}==["网址"],"domain without scheme")
    check(parse("www.example.org/post").map{$0.type}==["网址"],"www URL")
    check(parse("https : //example.test/path").map{$0.type}==["网址"],"spaced scheme")
    check(parse("192.0.2.14:443").map{$0.type}==["IP 地址"] && parse("300.1.2.3").isEmpty,"IPv4 including port")
    check(parse("image.png General Text 1:22:34").isEmpty,"no filename, channel or clock")
    check(parse("someone.dev@example.org").map{$0.type}==["邮箱"],"email, no duplicate URL or nickname")
    check(parse("Hello @river_11").map{$0.type}==["昵称"],"mention")
    for name in ["昵称：小满","Display name: Alex Smith","UserName: fox-2.3","雨の日 2 分钟前","bluebird 8 minutes ago"] {
        check(parse(name).map{$0.type}==["昵称"],"nickname in "+name)
    }
    var fields=Detector(img)
    fields.readTSV("5\t1\t1\t1\t1\t1\t40\t20\t110\t24\t99\tGeneral\n5\t1\t1\t1\t1\t2\t990\t20\t22\t22\t70\t@")
    check(fields.scan.marks.isEmpty,"no cross-column email from an icon")
    let ctx=bitmap(480,300)!
    ctx.setFillColor(gray:0.96,alpha:1)
    ctx.fill(CGRect(x:0,y:0,width:480,height:300))
    func member(_ y:Int) {
        ctx.setFillColor(gray:0.36,alpha:1)
        ctx.fillEllipse(in:CGRect(x:25,y:y,width:42,height:42))
        for x in stride(from:85,to:192,by:9) {ctx.fill(CGRect(x:x,y:y+12,width:5,height:18))}
    }
    member(42)
    var one=Detector(ctx.makeImage()!)
    one.detectChat(ctx.makeImage()!)
    check(one.scan.marks.isEmpty,"isolated toolbar icon ignored")
    member(110);member(178)
    let chat=ctx.makeImage()!
    var many=Detector(chat)
    many.detectChat(chat)
    let labels=many.scan.marks.filter{$0.type=="昵称"}, icons=many.scan.marks.filter{$0.type=="头像"}
    check(labels.count==3 && icons.count==3 && labels.allSatisfy{$0.box.minX<85 && $0.box.maxX>189},"three complete labels and three independent avatars")
    check(many.scan.marks.allSatisfy{en($0.type) != $0.type && en($0.reason) != $0.reason},"layout hint translations")
    let w=Workspace()
    w.limits=[20,60,90];w.policy=[:];w.marks=url+labels+icons;w.defaults()
    check(w.chosen==1 && w.marks[0].selected,"URL redacted, layout candidates left visible")
    w.group(labels.map{$0.id},true)
    w.policy=["头像":1];w.defaults()
    check(w.chosen==7,"select nicknames and enable avatar defaults")
    check(!result.marks.contains{$0.type=="昵称" || $0.type=="头像" || $0.type=="网址"},"no new categories on the original example")
}
checkChatDetection()

func parseTicket(_ line:String) -> Bool {
    var detector=Detector(img)
    detector.parse(line){r in CGRect(x:r.location*10,y:10,width:r.length*10,height:20)}
    return detector.scan.marks.map{$0.type}==["构建或工单号"]
}
func checkLocalVision() throws {
    let prefs=UserDefaults(suiteName:"censr.vision-test-"+UUID().uuidString)!
    let w=Workspace(preferences:prefs)
    w.limits=[20,60,90];w.policy=[:];w.defaults()
    let client=LocalVision(model:.primary,audience:.everyone)
    let eligible=w.eligible
    check(eligible.count==2 && eligible.allSatisfy{!$0.selected},"only unmasked items are eligible")
    let payload=try client.payload(w.image,w.marks,eligible)
    let messages=payload["messages"] as! [[String:Any]]
    let data=Data(base64Encoded:(messages.last!["images"] as! [String])[0])!
    let preview=decode(data)!
    check(preview.width==1280 && preview.height==896,"bounded thumbnail")
    let ctx=bitmap(preview.width,preview.height)!
    ctx.draw(preview,in:CGRect(x:0,y:0,width:preview.width,height:preview.height))
    let px=ctx.data!.assumingMemoryBound(to:UInt8.self)
    check(w.marks.filter{$0.selected}.allSatisfy{m in
        let tone=MaskTone.sample(for:m.box,in:w.image)
        let r=Int((tone.fill.r*255).rounded()), g=Int((tone.fill.g*255).rounded()), b=Int((tone.fill.b*255).rounded())
        let pos=(Int(m.box.midY*0.8)*preview.width+Int(m.box.midX*0.8))*4
        return abs(Int(px[pos])-r)<=2 && abs(Int(px[pos+1])-g)<=2 && abs(Int(px[pos+2])-b)<=2 && px[pos+3]==255
    },"mask before resizing and inference")
    let prompt=messages.last!["content"] as! String
    check(!prompt.contains("482731") && !prompt.contains("nova.lee") && !prompt.contains("563108"),"prompt does not copy OCR values")
    func reply(_ text:String)->[String:Any] {["done":true,"message":["content":text]]}
    let advice=try client.parse(reply(#"{"scene":"developer","labels":{"1":"technical","2":"identity"}}"#),eligible)
    check(advice.suggestions==[eligible[1].id] && w.chosen==5,"stable IDs and advisory output")
    check(advice.purposes[eligible[0].id] == .technical && advice.action(eligible[0].id)=="建议保留","preserve technical rationale")
    let kept=try client.parse(reply(#"{"scene":"account","labels":{"1":"technical","2":"public"}}"#),eligible)
    check(kept.suggestions.isEmpty && kept.purposes.count==2 && kept.explanation(for:eligible[1].id)=="可能是公开信息","visible decisions even without new masks")
    let unsure=try client.parse(reply(#"{"scene":"other","labels":{"1":"unknown","2":"public"}}"#),eligible)
    check(unsure.action(eligible[0].id)=="请确认","unknown is not a keep decision")
    let internalReply=reply(#"{"scene":"developer","labels":{"1":"internal","2":"public"}}"#)
    let publicAdvice=try client.parse(internalReply,eligible)
    let supportAdvice=try LocalVision(model:.primary,audience:.support).parse(internalReply,eligible)
    check(publicAdvice.suggestions==[eligible[0].id] && supportAdvice.suggestions.isEmpty,"audience-specific internal reference")
    for invalid in [#"{"scene":"chat","labels":{"0":"credential","2":"public"}}"#,#"{"scene":"chat","labels":{"1":"technical","3":"identity"}}"#,#"{"scene":"chat","labels":{"1":"technical"}}"#,#"{"scene":"chat","labels":{"1":"execute","2":"public"}}"#,#"{"scene":"invalid","labels":{}}"#,"broken"] {
        check((try? client.parse(reply(invalid),eligible))==nil,"reject malformed reply or invalid index")
    }
    w.toggle(eligible[1].id);w.toggle(eligible[1].id)
    w.policy=[eligible[0].type:2];w.defaults()
    check(w.eligible.isEmpty,"explicit choices and category preferences take priority")
    w.reviewScene()
    check(w.reviewing,"full image scan is available without eligible boxes")
    check(w.exportWarnings.contains(w.tr("AI 分析尚未完成，当前图片可能仍有遗漏。")),"unfinished AI scan is disclosed on export")
    w.clearReview()
    check(!w.reviewing && w.advice==nil,"cancel discovery")
    w.policy=[:];w.demo(profile:true)
    check(w.chosen==5 && w.eligible.count==4 && w.eligible.contains{$0.type=="昵称"},"new profile example with four reviewable regions")
    let extra=reply(#"{"scene":"account","labels":{},"new":[{"kind":"address","bbox_2d":[768,435,900,461]},{"kind":"address","bbox_2d":[768,408,898,445]},{"kind":"secret","bbox_2d":[368,403,576,435]},{"kind":"person","bbox_2d":[-6,120,60,80]},{"kind":"contact","bbox_2d":[0,0,999,999]}]}"#)
    let found=try client.parse(extra,[],image:w.image,existing:w.marks)
    check(found.additions.count==1 && found.additions[0].type=="住址","filter overlaps, duplicate boxes and invalid coordinates")
    let region=found.additions[0]
    check(region.box.contains(CGRect(x:1231,y:472,width:214,height:22)),"correct vertically offset model box with nearby text strokes")
    check(!region.selected && region.discovered && !w.tr.hint(region).contains("Score 0"),"new region stays a suggestion")
    w.acceptReview(found)
    check(w.marks.count==10 && w.chosen==5 && w.suggested.count==1,"add one pending region")
    let again=try client.parse(extra,[],image:w.image,existing:w.marks)
    check(again.additions.isEmpty,"repeat scan avoids duplicate masks")
    w.applyAdvice()
    check(w.chosen==6 && w.marks[0].fixed,"one tap includes the discovered region")
    w.undo();check(w.chosen==5 && w.marks.count==10,"undo approval")
    w.undo();check(w.marks.count==9,"undo discovery")
    w.policy=["住址":2];w.acceptReview(found)
    check(w.marks.count==9 && w.suggested.isEmpty,"honor explicit keep rule")
    w.policy=["住址":1];w.acceptReview(found)
    check(w.chosen==6,"honor explicit hide rule")
    w.policy=[:];w.demo(profile:true)
    let secret=try client.parse(reply(#"{"scene":"account","labels":{},"new":[{"kind":"secret","bbox_2d":[768,408,898,445]}]}"#),[],image:w.image,existing:w.marks)
    check(secret.additions.first?.risk == .high,"model discovery uses credential severity")
    w.acceptReview(secret)
    check(w.hasVisibleCredential && !w.marks[0].selected,"visible AI credential triggers export warning")
    w.applyAdvice()
    check(!w.hasVisibleCredential,"applying protection clears the warning")
    w.demo()
    let raised=try client.parse(reply(#"{"scene":"account","labels":{"1":"credential","2":"public"}}"#),w.eligible)
    w.acceptReview(raised)
    check(w.hasVisibleCredential,"credential reclassification guards an existing region")
    w.applyAdvice()
    check(!w.hasVisibleCredential,"masking a reclassified field clears the warning")
    w.undo()
    check(w.hasVisibleCredential,"undoing an AI mask restores the export warning")
    w.clearReview()
    check(w.hasVisibleCredential,"dismissing AI suggestions does not erase the warning")
    let box=w.eligible[0].box
    w.manual(box.insetBy(dx:4,dy:4))
    check(w.hasVisibleCredential,"partial manual coverage still warns")
    w.manual(box)
    check(!w.hasVisibleCredential,"full manual coverage resolves a credential warning")
    w.undo()
    check(w.hasVisibleCredential,"undoing complete coverage restores the warning")
    w.demo()
    check(!w.hasVisibleCredential,"credential flags do not carry over to another image")
    check(parseTicket("Internal ticket ID: INC-17439") && parseTicket("工单号：123456"),"English and Chinese ticket IDs")
    let tr=Translations(.english,root:URL(fileURLWithPath:FileManager.default.currentDirectoryPath))
    check(Scene.allCases.allSatisfy{tr($0.title) != $0.title} && Audience.allCases.allSatisfy{tr($0.title) != $0.title},"translated scene and audience")
}
try! checkLocalVision()

func checkProtection() {
    func scan(_ lines:[String]) -> [Mark] {
        var detector=Detector(img)
        for (row,text) in lines.enumerated() {
            detector.parse(text){ r in CGRect(x:22+r.location*9,y:20+row*25,width:r.length*9,height:17) }
        }
        detector.contextRegions()
        return detector.scan.marks
    }
    let inputs=[
        "Authorization: Bearer example-not-a-real-credential",
        "X-Client-Key: not-a-real-credential",
        "Cookie: session=example; state=example",
        "DATABASE_URL=postgresql://example:dummy@database.test/db",
        "AWS_SECRET_ACCESS_KEY=example-not-a-real-credential",
        "WECHAT_APIV3_KEY = \"example-not-a-real-credential\"",
        "https://example.test/auth?access_token=example%20only",
        "SMTP_PASS=not-a-real-credential"
    ]
    for (index,line) in inputs.enumerated() {
        let result=scan([line])
        check(result.contains{$0.type=="敏感字段" && $0.risk == .high && $0.box.maxX>=CGFloat(line.utf16.count*9+22)},"protect through end of credential \(index+1)")
    }
    let block=scan(["BEGIN OPENSSH PRIVATE KEY","only synthetic test text","one more line","END OPENSSH PRIVATE KEY"])
    check(block.contains{$0.risk == .high && $0.box.contains(CGRect(x:22,y:45,width:216,height:42))},"multiline credential block")
    let wrapped=scan(["登录验证码为","123456，请勿转发"])
    check(wrapped.contains{$0.risk == .high && $0.type=="验证码"},"code on the next row")
    let address=scan(["地址：示例市示例区样例街道","示例路8号5楼"])
    check(address.filter{$0.type=="住址"}.count==2,"two-row street address")
    check(scan(["Build: 123456","version 3.4.5","SHA256: abcdef0123456789abcdef","API_KEY=sk-xxxxxxxxxxxx","GITHUB_TOKEN=YOUR_TOKEN_HERE","000-000-0000"]).allSatisfy{$0.risk == .low},"ignore known placeholders and harmless numbers")
    check(scan(["API_KEY=example-secret-value","Public documentation"]).contains{$0.risk == .high},"document labels cannot suppress credentials")
    check(scan(["https://en.wikipedia.org/wiki/Example?token=example-private"]).contains{$0.risk == .high},"credential in an otherwise public URL")
    var cells=Detector(img)
    cells.readTSV("5\t1\t1\t1\t1\t1\t120\t80\t160\t20\t93\t13800000000",scale:2)
    check(cells.scan.marks.first?.box.contains(CGRect(x:60,y:40,width:80,height:10))==true,"map enlarged OCR back to source")
}
checkProtection()

func checkEnglishScreenshots() {
    func detect(_ lines: [(String,Int,Int)]) -> [Mark] {
        var d=Detector(img)
        for (text,x,y) in lines {
            d.parse(text){r in CGRect(x:x+9*r.location,y:y,width:9*r.length,height:18)}
        }
        d.contextRegions()
        return d.scan.marks
    }
    let shipping=detect([("Recipient: Ada Wells",10,40),("Phone: +1 (202) 555-0109",10,70),
                         ("Address: 10 Example St, Unit 7,",10,100),("Boston, MA 02110",10,130),
                         ("Your one-time verification code is",10,170),("122334. It expires soon.",10,200)])
    check(shipping.filter{$0.type=="住址" && $0.risk == .medium}.count==2,"English street and separate city/state/ZIP")
    check(shipping.contains{$0.type=="姓名" && $0.risk == .medium},"recipient")
    check(shipping.contains{$0.type=="电话" && $0.box.width>145},"full international phone number")
    check(shipping.contains{$0.type=="验证码" && $0.risk == .high && $0.box.width<80},"promote the code without hiding the sentence")
    let split=detect([("Recipient:",10,20),("Ada Wells",145,20),("(202)",10,55),("555-0198",83,55)])
    check(split.contains{$0.type=="电话" && $0.box.minX<12 && $0.box.maxX>150} && split.contains{$0.type=="姓名"},"separate observations on a shared baseline")
    check(detect([("Your login code is 420815",15,30)]).contains{$0.type=="验证码"},"inline code in English")
    check(detect([("Routing Number",12,24),("123456789",230,24),("SSN: 000-12-3456",12,50)]).filter{$0.risk == .high}.count==2,"routing field and SSN")
    check(detect([("X-Admin—Token: synthetic-test-only",10,20)]).contains{$0.risk == .high},"OCR punctuation variants")
    check(detect([("Can you confirm your address and phone number?",0,20),("Build number: 122334",0,50),("https://docs.example.org/status/500",0,80)]).allSatisfy{$0.risk == .low},"no default masks on questions, build numbers or sample documentation")
    check(detect([("https://docs.example.org/status/500?token=private-example",0,20)]).contains{$0.risk == .high},"protect token-bearing URLs even on example domains")
}
checkEnglishScreenshots()

func checkScanRecovery() {
    let name="dev.censr.scan."+UUID().uuidString
    let prefs=UserDefaults(suiteName:name)!
    defer {prefs.removePersistentDomain(forName:name)}
    prefs.set([2,3,101],forKey:"thresholds")
    prefs.set(["昵称":1],forKey:"rules")
    prefs.set(2,forKey:"shortcut")
    let w=Workspace(preferences:prefs)
    check(w.limits==[20,60,90] && w.policy["昵称"]==1 && w.keyIndex==2,"isolated defaults and invalid threshold recovery")
    w.manual(CGRect(x:20,y:20,width:40,height:30))
    let selected=w.marks.filter{$0.selected}.map{$0.id}
    w.acceptScan(Scan(engine:"手动模式",notes:["文字识别失败","二维码未检查","人脸未检查"]))
    check(w.history.count==1 && selected==w.marks.filter{$0.selected}.map{$0.id},"failed scan keeps previous masks and undo history")
    let qr=Mark(type:"二维码",risk:.medium,score:92,reason:"",box:CGRect(x:90,y:24,width:60,height:60))
    w.acceptScan(Scan(marks:[qr],engine:"Apple Vision",notes:["未读到文字"]))
    check(selected+[qr.id]==w.marks.filter{$0.selected}.map{$0.id},"QR results do not erase previous text masks when OCR fails")
    w.acceptScan(Scan(marks:[qr],engine:"Apple Vision",notes:["未读到文字"]))
    check(w.marks.filter{$0.type=="二维码"}.count==1,"repeat checks avoid duplicate QR marks")
    let email=Mark(type:"邮箱",risk:.medium,score:95,reason:"",box:CGRect(x:440,y:140,width:100,height:32))
    w.acceptScan(Scan(marks:[email],engine:"Tesseract",notes:["二维码未检查"],lines:3))
    check(w.marks.contains{$0.id==qr.id && $0.selected} && w.marks.contains{$0.id==email.id && $0.selected},"text-only rescan preserves QR masks")
    w.acceptScan(Scan(marks:[email],engine:"Apple Vision",lines:3))
    check(w.marks.count==2 && w.marks.contains{$0.manual} && w.notice.isEmpty,"complete scan updates automatic regions and keeps manual masks")
}
checkScanRecovery()

func checkAdaptiveMasks() {
    func solidCanvas(_ w:Int,_ h:Int,_ r:CGFloat,_ g:CGFloat,_ b:CGFloat,draw:((CGContext)->Void)?=nil)->CGImage {
        let c=bitmap(w,h)!
        c.setFillColor(red:r,green:g,blue:b,alpha:1)
        c.fill(CGRect(x:0,y:0,width:w,height:h))
        draw?(c)
        return c.makeImage()!
    }
    let box=CGRect(x:40,y:30,width:100,height:32)
    let mark=Mark(type:"验证码",risk:.high,score:96,reason:"",box:box)

    // 1. Zero interior leakage: completely different interior pixels yield identical output.
    let imgA=solidCanvas(200,100,0.56,0.91,0.31) { c in
        c.setFillColor(red:0.05,green:0.05,blue:0.05,alpha:1)
        c.fill(CGRect(x:44,y:100-58,width:92,height:24))
    }
    let imgB=solidCanvas(200,100,0.56,0.91,0.31) { c in
        c.setFillColor(red:1,green:0.1,blue:0.1,alpha:1)
        c.fill(CGRect(x:40,y:100-62,width:100,height:32))
    }
    let outA=render(imgA,[mark])!, outB=render(imgB,[mark])!
    let ca=bitmap(200,100)!, cb=bitmap(200,100)!
    ca.draw(outA,in:CGRect(x:0,y:0,width:200,height:100))
    cb.draw(outB,in:CGRect(x:0,y:0,width:200,height:100))
    let pa=ca.data!.assumingMemoryBound(to:UInt8.self), pb=cb.data!.assumingMemoryBound(to:UInt8.self)
    var identical=true
    for i in 0..<(200*100*4) where pa[i] != pb[i] { identical=false; break }
    check(identical,"adaptive mask leaks zero interior pixel information")

    // 2. Light background shifts subtly darker; dark background shifts subtly lighter.
    let greenTone=MaskTone.sample(for:box,in:imgA)
    check(greenTone.base.g>0.88 && greenTone.fill.luminance<greenTone.base.luminance && greenTone.fill.g>0.80,"green bubble mask stays harmonious and slightly darker")
    let darkImg=solidCanvas(200,100,0.12,0.14,0.20)
    let darkTone=MaskTone.sample(for:box,in:darkImg)
    check(darkTone.fill.luminance>darkTone.base.luminance,"dark background mask lifts subtly")

    // 3. Median ignores nearby divider/text outliers along part of the perimeter ring.
    let lined=solidCanvas(200,100,0.96,0.96,0.97) { c in
        c.setFillColor(red:0,green:0,blue:0,alpha:1)
        c.fill(CGRect(x:36,y:100-62,width:3,height:32))
    }
    let linedTone=MaskTone.sample(for:box,in:lined)
    check(linedTone.base.r>0.94 && linedTone.base.g>0.94 && linedTone.base.b>0.95,"perimeter median resists adjacent text/border outliers")

    // 4. Full-image box falls back cleanly without reading inside pixels.
    let full=Mark(type:"手动区域",risk:.high,score:100,reason:"",box:CGRect(x:0,y:0,width:200,height:100))
    check(MaskTone.sample(for:full.box,in:imgA)==MaskTone.fallback && render(imgA,[full]) != nil,"full-frame fallback is safe")
}
checkAdaptiveMasks()
