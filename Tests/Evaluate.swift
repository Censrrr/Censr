// Opt-in integration test. No file input: only synthetic images go to local Ollama.
import Foundation
import CoreGraphics
import CoreText

private struct Fixture {
    let name:String, image:CGImage, marks:[Mark], expected:Set<Int>
}
private func synthetic(_ chat:Bool,variant:Int=0)->Fixture {
    let g=bitmap(880,440)!
    g.setFillColor(gray:0.12,alpha:1);g.fill(CGRect(x:0,y:0,width:880,height:440))
    func label(_ text:String,_ x:Int,_ y:Int,_ size:CGFloat=23)->CGRect {
        let a:[NSAttributedString.Key:Any]=[NSAttributedString.Key(kCTFontAttributeName as String):CTFontCreateWithName("HelveticaNeue" as CFString,size,nil),NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0.96,alpha:1)]
        let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:a))
        g.textPosition=CGPoint(x:x,y:440-y);CTLineDraw(line,g)
        return CGRect(x:x-2,y:y-25,width:Int(CTLineGetTypographicBounds(line,nil,nil,nil))+5,height:34)
    }
    var marks=[Mark]()
    func candidate(_ text:String,_ type:String,_ x:Int,_ y:Int) {
        marks.append(Mark(type:type,risk:.low,score:40,reason:"",box:label(text,x,y),selected:false))
    }
    if chat {
        _=label("Team chat    /    团队群聊",42,57,29)
        for (i,p) in ["Mira_11","小满","あおい"].enumerated(){
            let y=124+100*i
            candidate(p,"昵称",45,y)
            _=label("10:0"+String(i),208,y,16)
            _=label(["Are you free on Friday?","这周五有空吗？","はい、午後に。"][i],45,y+36)
        }
    } else if variant>0 {
        _=label("技术支持    /    登录故障",42,55,29)
        let lines = variant==1 ? ["登录验证码","客户端版本号","公开客服邮箱"] : ["Internal ticket ID","Build number","Private email"]
        let values = variant==1 ? ["731024","125982","service@example.org"] : ["INC-17439","527138","sky@example.org"]
        for i in 0..<3 {
            let y=142+88*i
            _=label(lines[i],42,y)
            candidate(values[i],i<2 ? (variant==2 && i==0 ? "构建或工单号":"六位数") : (variant==1 ? "支持邮箱":"邮箱"),400,y)
        }
        return Fixture(name:variant==1 ? "labels-zh":"ticket",image:g.makeImage()!,marks:marks,expected:variant==1 ? [1] : [1,3])
    } else {
        _=label("Login support     /    登录问题",42,57,29)
        for (i,entry) in ["Build number","One-time login code","Public help desk"].enumerated(){
            let y=142+88*i
            _=label(entry,42,y)
            candidate(["614725","239176","help@example.org"][i],i==2 ? "支持邮箱":"六位数",400,y)
        }
    }
    return Fixture(name:chat ? "chat":"codes",image:g.makeImage()!,marks:marks,expected:chat ? [1,2,3] : [2])
}
@main struct Evaluate {
    static func checkDiscovery(_ model:VisionModel) async throws {
        let (image,preset)=sample(profile:true)
        let client=LocalVision(model:model,audience:.everyone)
        for allHidden in [false,true] {
            var marks=preset
            for i in marks.indices {
                marks[i].selected=allHidden || marks[i].score >= [20,60,90][marks[i].risk.rawValue]
            }
            let result=try await client.run(image,marks,marks.filter{!$0.selected})
            let expected=CGRect(x:1231,y:472,width:214,height:22)
            print("address scan",allHidden ? "no eligible boxes":"regular",result.additions.map{$0.type},result.seconds)
            guard result.additions.count==1,let proposal=result.additions.first,proposal.type=="住址",
                  proposal.box.contains(expected),!proposal.selected else {exit(1)}
        }
    }
    static func main() async {
        let args=CommandLine.arguments.dropFirst()
        guard let model=VisionModel(rawValue:args.first ?? VisionModel.primary.rawValue) else {exit(2)}
        if args.contains("--discover") {
            do {try await checkDiscovery(model);return} catch {print("Discovery error",error);exit(2)}
        }
        let (img,original)=sample()
        var marks=original
        for i in marks.indices {marks[i].selected=marks[i].score >= [20,60,90][marks[i].risk.rawValue]}
        let tests=args.contains("--extra") ? [synthetic(false,variant:1),synthetic(false,variant:2)] : [synthetic(false),synthetic(true),Fixture(name:"support",image:img,marks:marks,expected:[])]
        let url=URL(string:"http://127.0.0.1:11434/api/tags")!
        if let (data,_)=try? await LocalVision.session.data(from:url),
           let info=try? JSONSerialization.jsonObject(with:data) as? [String:Any],
           let list=info["models"] as? [[String:Any]],
           let hit=list.first(where:{$0["name"] as? String == model.rawValue}) {
            print("Model",model.rawValue,hit["digest"] as? String ?? "-",LocalVision.promptVersion)
        }
        var missed=0, extra=0, failed=0
        for a in Audience.allCases {
            for f in tests {
                let expected = (f.name=="ticket" && a == .support) ? Set([3]) : f.expected
                let candidates=f.marks.filter{!$0.selected}
                let start=Date()
                do {
                    let result=try await LocalVision(model:model,audience:a).run(f.image,f.marks,candidates)
                    let ids=Set(candidates.indices.filter{result.suggestions.contains(candidates[$0].id)}.map{$0+1})
                    missed+=expected.subtracting(ids).count
                    extra+=ids.subtracting(expected).count+result.additions.count
                    print(f.name,a.rawValue,result.scene.rawValue,ids.sorted(),"additional",result.additions.map{$0.type},"expected",expected.sorted(),String(format:"%.2fs",-start.timeIntervalSinceNow))
                } catch {
                    print(f.name,a.rawValue,"ERROR",error)
                    failed+=1
                    if failed==1 && f.name=="codes" && a == .everyone {exit(2)}
                }
                fflush(stdout)
            }
        }
        print("missed",missed,"extra",extra,"errors",failed)
        if failed>0 || missed>0 || extra>0 {exit(1)}
    }
}
