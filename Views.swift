import SwiftUI
import UniformTypeIdentifiers

// A native backdrop is installed by Host. Only controls over the canvas use
// within-window material. The image and its exported masks stay fully opaque.
private let violet=Color(red:0.37,green:0.285,blue:0.87)
private let maskInk=Color(.sRGB,red:0.09,green:0.105,blue:0.16,opacity:1)
private let hair=Color.primary.opacity(0.09)
private let seconds=0.18

extension Risk {
    var tint:Color { [.red,.orange,.blue][rawValue] }
}
extension Mark {
    var symbol:String {
        if manual {return "rectangle.dashed"}
        switch type {
        case "邮箱","疑似邮箱": return "envelope"
        case "支持邮箱":return "at"
        case "住址":return "mappin.and.ellipse"
        case "私人群组":return "person.2"
        case "电话","个人联系方式":return "phone"
        case "本机路径":return "folder"
        case "验证码":return "lock"
        case "敏感字段":return "key"
        case "人脸","姓名":return "person"
        case "昵称":return "at"
        case "头像":return "person.crop.circle"
        case "网址":return "link"
        case "IP 地址":return "network"
        case "二维码":return "qrcode"
        case "构建或工单号":return "hammer"
        default:return "number"
        }
    }
}
struct Frost:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) var opaque
    @Environment(\.colorScheme) var scheme
    let radius:CGFloat
    func body(content:Content)->some View {
        let outline=RoundedRectangle(cornerRadius:radius,style:.continuous)
        content.background {
            if opaque {outline.fill(Color(nsColor:.controlBackgroundColor))}
            else {outline.fill(.thinMaterial)}
        }.overlay(outline.strokeBorder(Color.white.opacity(scheme == .dark ? 0.14:0.56),lineWidth:0.8).allowsHitTesting(false))
        .shadow(color:.black.opacity(scheme == .dark ? 0.16:0.07),radius:9,x:0,y:3)
    }
}
struct Tool:View {
    let symbol:String
    let title:String
    let active:Bool
    let action:()->Void
    @State private var over=false
    @Environment(\.isEnabled) private var enabled
    init(_ symbol:String,_ title:String,active:Bool=false,action:@escaping ()->Void){
        self.symbol=symbol;self.title=title;self.active=active;self.action=action
    }
    var body:some View {
        Button(action:action){
            Image(systemName:symbol).font(.system(size:15,weight:.medium)).symbolRenderingMode(.monochrome)
                .frame(width:30,height:29).contentShape(Rectangle())
                .foregroundStyle(active ? Color.white : Color.primary.opacity(0.83))
                .background(active ? violet : Color.primary.opacity(over && enabled ? 0.08:0),in:RoundedRectangle(cornerRadius:8))
        }.buttonStyle(.plain).onHover{over=$0}.help(title).accessibilityLabel(title)
    }
}
struct CopyAction:View {
    @ObservedObject var w:Workspace
    @State private var over=false
    var body:some View {
        Button {w.export(copy:true)} label:{
            Label(w.tr("复制"),systemImage:"doc.on.doc").labelStyle(.titleAndIcon)
                .font(.system(size:13,weight:.semibold)).foregroundStyle(.white)
                .frame(width:78,height:29)
                .background {Capsule().fill(violet).brightness(over ? 0.07:0)}
                .overlay(Capsule().strokeBorder(.white.opacity(0.2),lineWidth:0.7))
                .contentShape(Capsule())
        }.buttonStyle(.plain).help(w.tr("复制处理后的 PNG   ⌘C")).accessibilityLabel(w.tr("复制处理后的图片"))
        .onHover{over=$0}.disabled(w.busy)
    }
}
struct InputTools:View {
    @ObservedObject var w:Workspace
    var body:some View {
        HStack(spacing:5) {
            Tool("viewfinder",w.tr("选区截图")+(w.keyOK ? "   "+w.shortcut:"")){w.host?.capture()}
            Tool("folder",w.tr("打开图片   ⌘O")){w.open()}
            Tool("doc.on.clipboard",w.tr("粘贴图片   ⌘V")){w.paste()}
        }.disabled(w.busy)
    }
}
struct OutputTools:View {
    @ObservedObject var w:Workspace
    @State private var prefs=false
    var body:some View {
        HStack(spacing:5) {
            Tool("slider.horizontal.3",w.tr("截图和遮挡偏好"),active:prefs){prefs.toggle()}
                .popover(isPresented:$prefs,arrowEdge:.bottom){Preferences(w:w)}
            Tool("sidebar.right",w.inspector ? w.tr("隐藏检查栏   ⌘I"):w.tr("显示检查栏   ⌘I")){w.inspector.toggle()}
            Tool("square.and.arrow.down",w.tr("保存 PNG   ⌘S")){w.export(copy:false)}
            CopyAction(w:w).padding(.leading,6)
        }.disabled(w.busy)
    }
}
private extension RGBColor {
    var color:Color { Color(.sRGB,red:r,green:g,blue:b,opacity:1) }
}
struct Artboard:View {
    @ObservedObject var w:Workspace
    @State private var draft=CGRect.zero
    func overlayMark(_ m:Mark,scale:CGFloat)->some View {
        let b=m.box.integral
        let focus=(w.hover ?? w.focus)==m.id
        let stroke=(focus || m.discovered) ? Color(red:0.61,green:0.54,blue:1) : m.risk.tint
        let tone=m.selected ? w.maskTone(for:b) : nil
        let pad=MaskTone.plateInsets(for:b.size)
        let plateSize=CGSize(width:max(1,b.width-2*pad.dx),height:max(1,b.height-2*pad.dy))
        let radius=MaskTone.plateRadius(for:plateSize)*scale
        return ZStack {
            if let tone {
                RoundedRectangle(cornerRadius:radius,style:.continuous)
                    .fill(tone.fill.color)
                    .padding(.horizontal,pad.dx*scale)
                    .padding(.vertical,pad.dy*scale)
            } else {
                Color.clear
            }
        }
        .overlay {
            if focus {
                RoundedRectangle(cornerRadius:m.selected ? radius : 0,style:.continuous)
                    .strokeBorder(stroke,lineWidth:2)
                    .padding(.horizontal,m.selected ? pad.dx*scale : 0)
                    .padding(.vertical,m.selected ? pad.dy*scale : 0)
            } else if !m.selected {
                Rectangle().strokeBorder(stroke,style:StrokeStyle(lineWidth:1.2,dash:[4,3]))
            }
        }
        .frame(width:b.width*scale,height:b.height*scale).contentShape(Rectangle())
        .onTapGesture{w.toggle(m.id)}
        .onHover{inside in if inside {w.hover=m.id} else if w.hover==m.id {w.hover=nil}}
        .help(w.tr.category(m.type)+" · "+w.hint(m)+" · "+(m.selected ? w.tr("点击保留"):w.tr("点击遮挡")))
        .accessibilityLabel(w.tr.category(m.type)+" · "+(m.selected ? w.tr("已遮挡"):w.tr("保留中")))
        .offset(x:b.minX*scale,y:b.minY*scale)
    }
    var body:some View {
        GeometryReader { proxy in
            let scale=min(proxy.size.width/w.size.width,proxy.size.height/w.size.height)
            let width=w.size.width*scale,height=w.size.height*scale
            ZStack(alignment:.topLeading){
                Image(decorative:w.image,scale:1).resizable().frame(width:width,height:height).background(Color.white)
                if !w.original {
                    // Pass 1: Wipe full bounds with background median so adjacent pills never overlap bases.
                    ForEach(w.marks.filter(\.selected)) { m in
                        let b=m.box.integral
                        Rectangle().fill(w.maskTone(for:b).base.color)
                            .frame(width:b.width*scale,height:b.height*scale)
                            .offset(x:b.minX*scale,y:b.minY*scale)
                            .allowsHitTesting(false)
                    }
                    // Pass 2: Interactive borderless plates and dashed guides.
                    ForEach(w.marks.sorted{!$0.selected && $1.selected}) { m in
                        overlayMark(m,scale:scale)
                    }
                }
                if w.draw {
                    Rectangle().fill(Color.clear).contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance:2,coordinateSpace:.local)
                            .onChanged{v in draft=CGRect(x:min(v.startLocation.x,v.location.x),y:min(v.startLocation.y,v.location.y),width:abs(v.translation.width),height:abs(v.translation.height))}
                            .onEnded{_ in w.manual(draft.applying(CGAffineTransform(scaleX:1/scale,y:1/scale)));draft = .zero})
                        .onDisappear{draft = .zero}
                    Rectangle().fill(maskInk.opacity(0.80)).overlay(Rectangle().stroke(.white,lineWidth:1))
                        .frame(width:draft.width,height:draft.height).offset(x:draft.minX,y:draft.minY).allowsHitTesting(false)
                }
            }.frame(width:width,height:height).clipped()
                .overlay(Rectangle().strokeBorder(hair,lineWidth:0.6).allowsHitTesting(false))
                .shadow(color:.black.opacity(0.18),radius:14,x:0,y:7)
                .frame(width:proxy.size.width,height:proxy.size.height)
        }
    }
}
struct MarkRow:View {
    @ObservedObject var w:Workspace
    let m:Mark
    let siblings:[Mark]
    private var title:String {
        if m.reason=="内部工单标识" && siblings.filter({$0.reason==m.reason}).count==1 {return w.tr("工单号")}
        let number=(siblings.firstIndex(where:{$0.id==m.id}) ?? 0)+1
        return w.tr.category(m.type)+(siblings.count>1 ? " \(number)":"")
    }
    var body:some View {
        let focused=(w.hover ?? w.focus)==m.id
        HStack(spacing:7) {
            Button{w.focus=w.focus==m.id ? nil:m.id} label:{
                HStack(spacing:9){
                    Image(systemName:m.symbol).frame(width:18).foregroundStyle(.secondary)
                    VStack(alignment:.leading,spacing:2){
                        Text(title).lineLimit(1).minimumScaleFactor(0.84)
                        if let a=w.advice,let purpose=a.purposes[m.id],!m.fixed {
                            Text(w.tr(m.discovered ? "AI 新发现" : purpose.title)+" · "+w.tr(a.action(m.id)))
                                .lineLimit(1).minimumScaleFactor(0.78).font(.system(size:10.5))
                                .foregroundStyle(a.suggestions.contains(m.id) ? violet : Color.secondary)
                        }
                    }
                    Spacer(minLength:0)
                    if !m.fixed && !m.selected && w.advice?.suggestions.contains(m.id)==true {
                        Image(systemName:"sparkles").font(.caption).foregroundStyle(violet).help(w.tr("建议遮挡"))
                    }
                    if m.fixed && !m.manual {Image(systemName:"hand.raised").font(.caption2).foregroundStyle(.secondary)}
                }.frame(height:w.advice?.purposes[m.id] != nil && !m.fixed ? 40:33).contentShape(Rectangle())
            }.buttonStyle(.plain).help(w.hint(m)+" · "+w.tr("点选调整范围")).accessibilityHint(w.hint(m))
            if siblings.count>1 && !m.manual {
                let all=siblings.allSatisfy{$0.selected}
                let label=w.tr(all ? "保留全部%@":"遮挡全部%@",w.tr.category(m.type))
                Button{w.group(siblings.map{$0.id},!all)} label:{
                    Image(systemName:"square.stack").font(.system(size:12)).foregroundStyle(.secondary).frame(width:21,height:26)
                }.buttonStyle(.plain).help(label).accessibilityLabel(label)
            }
            Button{w.toggle(m.id)} label:{
                Image(systemName:m.selected ? "checkmark.circle.fill":"circle")
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(m.selected ? Color.white : Color.secondary.opacity(0.65),violet)
                    .font(.system(size:17,weight:.medium)).frame(width:23,height:28)
            }.buttonStyle(.plain).help(m.selected ? w.tr("保留该区域"):w.tr("遮挡该区域"))
                .accessibilityLabel(title).accessibilityValue(m.selected ? w.tr("已遮挡"):w.tr("保留中"))
        }.padding(.horizontal,8)
        .background(violet.opacity(focused ? 0.13:0),in:RoundedRectangle(cornerRadius:8))
        .onHover{inside in if inside {w.hover=m.id} else if w.hover==m.id {w.hover=nil}}
        .contextMenu {
            Button(w.tr("遮挡本类别")){w.group(siblings.map{$0.id},true)}
            Button(w.tr("保留本类别")){w.group(siblings.map{$0.id},false)}
            Divider()
            Button(w.tr("扩大遮挡")){w.adjust(m.id,4)}
            Button(w.tr("缩小遮挡")){w.adjust(m.id,-4)}
            if m.manual {Button(w.tr("删除手动框")){w.remove(m.id)}}
        }
    }
}
struct ReviewSummary:View {
    @ObservedObject var w:Workspace
    let result:SceneAdvice
    @State private var details=false
    var body:some View {
        let items=w.marks.filter{result.purposes[$0.id] != nil}
        let uncertain=result.purposes.values.filter{$0 == .unknown}.count
        let remaining=w.suggested.count
        let message=result.purposes.isEmpty ? w.tr("未发现新区域") : remaining>0 ? w.tr("建议遮挡 %ld 处",remaining)
            : uncertain>0 ? w.tr("%ld 处需确认",uncertain)
            : result.suggestions.isEmpty ? w.tr("建议全部保留") : w.tr("建议已处理")
        Button{details.toggle()} label:{
            VStack(alignment:.leading,spacing:4) {
                HStack(spacing:4) {
                    Text(!result.additions.isEmpty ? w.tr("AI 新增 %ld 处",result.additions.count) :
                            result.purposes.isEmpty ? w.tr("AI 全图检查") : w.tr("AI 已看 %ld 处",result.purposes.count)).fontWeight(.medium)
                    Spacer(minLength:0)
                    Text(message).foregroundStyle(remaining>0 ? violet:Color.secondary)
                    Image(systemName:"chevron.right").font(.system(size:9)).foregroundStyle(.secondary)
                }.lineLimit(1).minimumScaleFactor(0.8)
                Text(result.model.name+" · "+w.tr(result.audience.title)+" · "+String(format:"%.1f s",result.seconds))
                    .foregroundStyle(.secondary).font(.system(size:10.5))
            }.font(.system(size:11.5)).frame(maxWidth:.infinity,alignment:.leading)
             .padding(9).background(violet.opacity(0.075),in:RoundedRectangle(cornerRadius:10))
             .contentShape(Rectangle())
        }.buttonStyle(.plain).help(w.tr("查看逐项判断")).padding(.horizontal,10).padding(.bottom,9)
        .popover(isPresented:$details,arrowEdge:.leading){
            VStack(alignment:.leading,spacing:9){
                HStack {
                    Label(w.tr("逐项判断"),systemImage:"sparkles").font(.headline)
                    Spacer()
                    Text(w.tr(result.scene.title)).foregroundStyle(.secondary)
                }
                Text(w.tr(items.isEmpty ? "没有新增建议。请检查头像、边缘和未遮挡的文字。" : "已检查预览图，请确认新框的范围。")).font(.caption).foregroundStyle(.secondary)
                if result.limited {Text(w.tr("本次只分析前 80 个可选区域")).foregroundStyle(.orange).font(.caption)}
                ScrollView {
                    VStack(spacing:1) {
                        ForEach(items){m in
                            if let purpose=result.purposes[m.id] {
                                Button {
                                    w.focus=m.id;w.original=false;w.draw=false;details=false
                                } label:{
                                    HStack(spacing:9) {
                                        Image(systemName:m.symbol).frame(width:18)
                                        VStack(alignment:.leading,spacing:3){
                                            Text(w.tr.category(m.type)).fontWeight(.medium)
                                            Text(w.tr(purpose.title)).foregroundStyle(.secondary).font(.caption)
                                        }
                                        Spacer()
                                        Text(w.tr(result.action(m.id))).font(.caption)
                                            .foregroundStyle(result.suggestions.contains(m.id) ? violet : Color.secondary)
                                        Image(systemName:"scope").foregroundStyle(.secondary)
                                    }.padding(7).background(w.hover==m.id ? violet.opacity(0.1):.clear,in:RoundedRectangle(cornerRadius:8))
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain).help(w.hint(m))
                                .onHover{inside in if inside {w.hover=m.id} else if w.hover==m.id {w.hover=nil}}
                            }
                        }
                    }
                }.frame(height:min(296,CGFloat(items.count)*50))
                if !items.isEmpty {Text(w.tr("点选条目可在图中定位")).font(.caption).foregroundStyle(.secondary)}
            }.padding(16).frame(width:300).onDisappear{w.hover=nil}
        }
    }
}
struct SceneControl:View {
    @ObservedObject var w:Workspace
    @State private var configure=false
    var body:some View {
        HStack(spacing:6){
            if w.reviewing {
                ProgressView().controlSize(.small)
                Text(w.inferring ? w.tr("AI 正在检查全图…") : w.tr("准备遮挡预览…")).font(.callout)
                Spacer()
                Tool("xmark",w.tr("停止分析")){w.clearReview()}
            } else {
                Button{configure.toggle()} label:{
                    HStack(spacing:5){
                        Image(systemName:w.visionIssue==nil ? "sparkles":"exclamationmark.circle")
                            .foregroundStyle(w.visionIssue==nil ? violet : Color.orange)
                        Text(w.tr(w.advice?.scene.title ?? (w.visionIssue?.rawValue ?? "场景分析")))
                            .lineLimit(1).truncationMode(.tail)
                        Image(systemName:"chevron.down").font(.system(size:9))
                    }.font(.system(size:12,weight:.medium))
                }.buttonStyle(.plain).help(w.visionIssue.map{w.tr($0.rawValue)} ?? (w.visionModel.name+" · "+w.tr(w.audience.title)))
                .popover(isPresented:$configure){
                    VStack(alignment:.leading,spacing:12){
                        Label(w.tr("本机视觉模型"),systemImage:"sparkles").font(.headline)
                        Picker(w.tr("分享对象"),selection:$w.audience){
                            ForEach(Audience.allCases,id:\.self){a in Text(w.tr(a.title)).tag(a)}
                        }.pickerStyle(.segmented).labelsHidden().onChange(of:w.audience){_,_ in w.clearReview()}
                        Picker(w.tr("模型"),selection:$w.visionModel){
                            ForEach(VisionModel.allCases,id:\.self){m in Text(m.name).tag(m)}
                        }.onChange(of:w.visionModel){_,_ in w.clearReview()}
                        Text(w.tr("本机 Ollama 会检查已遮挡的预览图，寻找遗漏。"))
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                        if let issue=w.visionIssue {
                            Text(w.tr(issue.rawValue)).foregroundStyle(.orange).font(.callout)
                            if issue == .offline, let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.electron.ollama") ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.ollama.ollama") {
                                Button(w.tr("打开 Ollama")){NSWorkspace.shared.open(url)}
                            } else if issue == .missing || issue == .offline {
                                Text("ollama pull "+w.visionModel.rawValue).font(.system(.caption,design:.monospaced)).textSelection(.enabled)
                            }
                        }
                        if w.eligible.isEmpty {
                            Text(w.tr("检查全图中遗漏的隐私信息")).font(.callout).fixedSize(horizontal:false,vertical:true)
                        } else {
                            Text(w.tr("待分析 %ld 处",min(w.eligible.count,LocalVision.limit))+" · "+w.tr("已遮挡 %ld 处",w.chosen)).font(.callout)
                        }
                        if w.eligible.count>LocalVision.limit {
                            Text(w.tr("本次只分析前 80 个可选区域")).font(.caption).foregroundStyle(.orange)
                        }
                        HStack {
                            if w.advice != nil {Button(w.tr("清除建议")){w.clearReview();configure=false}}
                            Spacer()
                            Button(w.tr("分析预览图")){configure=false;w.reviewScene()}.buttonStyle(.borderedProminent)
                        }
                    }.frame(width:258).padding(16)
                }
                Spacer(minLength:0)
                if let advice=w.advice {
                    if !w.suggested.isEmpty {
                        Button(w.tr("遮挡 %ld 处",w.suggested.count)){w.applyAdvice()}
                            .buttonStyle(.bordered).controlSize(.small).help(w.tr("仅添加建议的遮挡，可撤销"))
                    } else {
                        Tool("slider.horizontal.3",w.tr("本机视觉模型")){configure.toggle()}
                    }
                    if advice.limited {Image(systemName:"info.circle").help(w.tr("本次只分析前 80 个可选区域"))}
                } else if w.visionIssue != nil {
                    Tool("arrow.clockwise",w.tr("重试")){w.reviewScene()}
                }
            }
        }.padding(.horizontal,15).frame(height:38)
    }
}
struct Inspector:View {
    @ObservedObject var w:Workspace
    @Environment(\.colorScheme) var scheme
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack{
                Text(w.tr("遮挡")).font(.system(size:15,weight:.semibold))
                Text("\(w.chosen)/\(w.marks.count)").monospacedDigit().font(.system(size:12)).foregroundStyle(Color.primary.opacity(0.78)).help(w.tr("已遮挡 / 已标注"))
                Spacer()
                Tool("arrow.clockwise",w.tr("重新分析原图，保留手动选择并清空撤销记录")){w.analyze()}
            }.padding(.leading,17).padding(.trailing,10).frame(height:47)
            Divider().padding(.horizontal,14)
            SceneControl(w:w)
            if let result=w.advice {ReviewSummary(w:w,result:result)}
            Divider().padding(.horizontal,14)
            ScrollView{
                VStack(alignment:.leading,spacing:0){
                    if w.marks.isEmpty {
                        Image(systemName:"viewfinder").font(.title2).padding(.top,34)
                        Text(w.busy ? w.tr("正在分析"):w.tr("暂无标注")).font(.callout).foregroundStyle(.secondary).padding(.top,6)
                    }
                    ForEach(Risk.allCases,id:\.rawValue){risk in
                        let items=w.marks.filter{$0.risk==risk}
                        if !items.isEmpty {
                            let on=items.allSatisfy{$0.selected}
                            let label=w.tr(on ? "保留全部%@":"遮挡全部%@",w.tr(risk.name))
                            HStack(spacing:7){
                                Circle().fill(risk.tint).frame(width:6,height:6)
                                Text(w.tr(risk.name)).font(.system(size:12,weight:.medium)).foregroundStyle(Color.primary.opacity(0.78))
                                Spacer()
                                Button{w.group(items.map{$0.id},!on)} label:{
                                    Image(systemName:on ? "checkmark.square.fill":items.contains{$0.selected} ? "minus.square.fill":"square")
                                        .foregroundStyle(.secondary).frame(width:23,height:23)
                                }.buttonStyle(.plain).help(label).accessibilityLabel(label)
                            }.padding(.leading,13).padding(.trailing,8).padding(.top,8).padding(.bottom,2)
                            ForEach(items){m in MarkRow(w:w,m:m,siblings:items.filter{$0.type==m.type})}
                        }
                    }
                }.padding(.horizontal,8).padding(.bottom,10)
            }
            Divider().padding(.horizontal,14)
            HStack {
                Tool("info.circle",w.details){w.info.toggle()}
                    .popover(isPresented:$w.info){
                        VStack(alignment:.leading,spacing:9){
                            Text(w.sourceTitle).font(.headline)
                            Text("\(w.image.width) × \(w.image.height) px")
                            Text(w.tr(w.engine)).foregroundStyle(.secondary)
                            Text(w.tr("实色区域会遮挡，虚线仅提示。")).font(.caption)
                            Divider()
                            Button(w.tr("打开示例")){w.info=false;w.demo()}
                        }.padding(16).frame(width:220)
                    }
                Spacer()
                Button{w.analyze(verify:true)}label:{Label(w.tr("复查成品"),systemImage:"checkmark.shield").padding(.horizontal,4)}
                    .buttonStyle(.plain).foregroundStyle(scheme == .dark ? Color(red:0.80,green:0.76,blue:1):Color(red:0.29,green:0.21,blue:0.68)).help(w.tr("检查遮挡后的图片"))
            }.padding(.horizontal,12).frame(height:48)
        }.frame(width:w.tr.language == .english ? 245:222).modifier(Frost(radius:18))
    }
}
struct Preferences:View {
    @ObservedObject var w:Workspace
    @State var tab=0
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            Picker(w.tr("设置"),selection:$tab){ Text(w.tr("通用")).tag(0);Text(w.tr("类别")).tag(1) }.pickerStyle(.segmented).labelsHidden()
            if tab==0 {
                Picker(w.tr("语言"),selection:Binding(get:{w.language},set:{w.selectLanguage($0)})){
                    Text(w.tr("跟随系统")).tag(Language.system)
                    Text(verbatim:"简体中文").tag(Language.chinese)
                    Text(verbatim:"English").tag(Language.english)
                }
                Picker(w.tr("截图快捷键"),selection:$w.keyIndex){
                    Text("⌘ ⇧ 2").tag(0);Text("⌘ ⇧ 6").tag(1);Text("⌃ ⌥ S").tag(2)
                }.onChange(of:w.keyIndex){_,_ in w.host?.register()}
                if !w.keyOK {Text(w.tr("按键不可用，请另选一组")).foregroundStyle(.red)}
                Divider()
                Text(w.tr("自动遮挡阈值")).font(.headline)
                ForEach(Risk.allCases,id:\.rawValue){r in
                    let i=r.rawValue
                    HStack{
                        Circle().fill(r.tint).frame(width:6,height:6)
                        Text(w.tr(r.name)).frame(width:w.tr.language == .english ? 85:48,alignment:.leading)
                        Slider(value:Binding(get:{Double(w.limits[i])},set:{v in w.limits[i]=Int(v);w.store()}),in:0...100,step:1).accessibilityLabel(w.tr(r.name))
                        Text("\(w.limits[i])").monospacedDigit().frame(width:25)
                    }
                }
                Text(w.tr("阈值越低，自动遮挡越多。手动选择优先。")).font(.caption).foregroundStyle(.secondary).help(w.tr("分数用于筛选，并非概率"))
            } else {
                ScrollView{
                    ForEach(["网址","昵称","头像","住址","私人群组","个人联系方式","IP 地址","验证码","敏感字段","长号码","邮箱","疑似邮箱","电话","本机路径","人脸","二维码","姓名","构建或工单号","六位数","支持邮箱"],id:\.self){k in
                        HStack{Text(w.tr(k));Spacer();Picker(w.tr(k),selection:Binding(get:{w.policy[k] ?? 0},set:{v in w.policy[k]=v;w.store()})){
                            Text(w.tr("按分数")).tag(0);Text(w.tr("总是遮挡")).tag(1);Text(w.tr("默认保留")).tag(2)
                        }.labelsHidden().frame(width:124)}.padding(.vertical,3).padding(.trailing,10)
                    }
                }.frame(height:223)
            }
            Divider()
            Button(w.tr("恢复默认偏好")){w.limits=[20,60,90];w.policy=[:];w.store()}.buttonStyle(.borderless)
        }.padding(18).frame(width:338).tint(violet)
    }
}
struct Notice:View {
    @ObservedObject var w:Workspace
    var body:some View {
        let risk=w.hasVisibleCredential
        if !w.notice.isEmpty || risk {
            let message=[risk ? w.tr("高风险内容可见"):"",w.notice].filter{!$0.isEmpty}.joined(separator:" · ")
            HStack(spacing:6){
                Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message).lineLimit(2).minimumScaleFactor(0.88).font(.system(size:12,weight:.medium))
            }.help(message).padding(.vertical,6).padding(.horizontal,10).modifier(Frost(radius:10))
        }
    }
}
struct Tools:View {
    @ObservedObject var w:Workspace
    var body:some View {
        HStack(spacing:5) {
            Tool("arrow.uturn.backward",w.tr("撤销   ⌘Z")){w.undo()}.disabled(w.history.isEmpty)
            Divider().frame(height:16)
            Tool("rectangle.dashed",w.tr("拖动画框遮挡"),active:w.draw){
                w.original=false;w.draw.toggle();w.focus=nil
            }
            Tool(w.original ? "eye.fill":"eye",w.tr("查看原图或返回预览"),active:w.original){
                w.draw=false;w.original.toggle();w.focus=nil
            }
            if let m=w.marks.first(where:{$0.id==w.focus}),!w.draw && !w.original {
                Divider().frame(height:16)
                Tool("minus.magnifyingglass",w.tr("缩小遮挡框")){w.adjust(m.id,-4)}
                Tool("plus.magnifyingglass",w.tr("扩大遮挡框")){w.adjust(m.id,4)}
                if m.manual {Tool("trash",w.tr("删除手动框")){w.remove(m.id)}}
            }
        }.padding(.horizontal,7).padding(.vertical,5).modifier(Frost(radius:15))
    }
}
struct Feedback:View {
    @ObservedObject var w:Workspace
    @State var text=""
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        ZStack {
            if !text.isEmpty {
                Text(text).font(.callout).lineLimit(2).padding(.vertical,8).padding(.horizontal,13)
                    .modifier(Frost(radius:12)).transition(.opacity)
            }
        }.allowsHitTesting(false)
        .task(id:w.feedbackKey){
            text=""
            guard !w.busy,!w.status.isEmpty else{return}
            text=w.status
            try? await Task.sleep(for:.seconds(2.6))
            if !Task.isCancelled {withAnimation(reduced ? nil:.easeOut(duration:seconds)){text=""}}
        }
    }
}
struct Editor:View {
    @ObservedObject var w:Workspace
    @State var targeted=false
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.accessibilityReduceTransparency) var opaque
    var canvas:some View {
        VStack(spacing:0){
            Group {
                if w.busy {
                    VStack(spacing:14){ProgressView().controlSize(.small);Text(w.status).foregroundStyle(.secondary)}
                } else {
                    Artboard(w:w)
                }
            }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(.horizontal,26).padding(.vertical,16)
            ZStack {
                HStack {
                    if w.original || w.draw {
                        Text(w.original ? w.tr("原图") : w.tr("画框")).fontWeight(.medium)
                    } else {
                        Text(w.source.hasPrefix("示例") ? w.tr("示例") : "\(w.image.width) × \(w.image.height)")
                            .font(.system(size:11)).foregroundStyle(.secondary)
                            .help(w.details)
                    }
                    Spacer()
                }.padding(.horizontal,25)
                Tools(w:w)
                if !w.busy {
                    HStack {
                        Spacer()
                        Notice(w:w).frame(maxWidth:133,alignment:.trailing)
                    }.padding(.trailing,12)
                }
            }.frame(height:44)
        }.padding(.bottom,16)
    }
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:0){
                canvas
                if w.inspector {
                    Inspector(w:w).padding(.trailing,14).padding(.vertical,15)
                        .transition(.move(edge:.trailing).combined(with:.opacity))
                }
            }
        }.frame(minWidth:770,minHeight:482)
        .background {
            if opaque { Color(nsColor:.windowBackgroundColor) }
            else {
                LinearGradient(colors:[scheme == .dark ? Color(red:0.105,green:0.095,blue:0.19).opacity(0.59) : violet.opacity(0.11),Color.clear,Color.indigo.opacity(0.12)],startPoint:.topLeading,endPoint:.bottomTrailing)
            }
        }
        .tint(violet).disabled(w.busy)
        .animation(reduced ? nil:.easeOut(duration:seconds),value:w.inspector)
        .overlay(alignment:.bottom){Feedback(w:w).padding(.bottom,70)}
        .overlay{if targeted {RoundedRectangle(cornerRadius:12).strokeBorder(violet,lineWidth:3).allowsHitTesting(false)}}
        .onDrop(of:[UTType.fileURL.identifier],isTargeted:$targeted){ items in
            guard let first=items.first,!w.busy else{return false}
            first.loadDataRepresentation(forTypeIdentifier:UTType.fileURL.identifier){data,_ in
                if let data=data,let url=URL(dataRepresentation:data,relativeTo:nil),url.isFileURL {DispatchQueue.main.async{w.load(url)}}
            }
            return true
        }
    }
}
struct Preview:View {
    @ObservedObject var w:Workspace
    let pic:CGImage
    var body:some View {
        VStack(spacing:9){
            Button{w.host?.show()}label:{
                Image(decorative:pic,scale:1).resizable().scaledToFit()
                    .frame(width:286,height:158).contentShape(Rectangle())
            }.buttonStyle(.plain).help(w.tr("展开检查")).accessibilityLabel(w.tr("展开检查"))
            Notice(w:w)
            HStack(spacing:4){
                Tool("arrow.up.left.and.arrow.down.right",w.tr("展开检查")){w.host?.show()}
                Text("\(w.chosen)/\(w.marks.count)").font(.callout).monospacedDigit().foregroundStyle(.secondary).help(w.tr("已遮挡 / 已标注"))
                Spacer()
                Tool("square.and.arrow.down",w.tr("保存 PNG")){w.export(copy:false)}
                CopyAction(w:w)
                Tool("xmark",w.tr("关闭预览")){w.host?.panel?.close()}
            }
        }.padding(11).frame(width:310).modifier(Frost(radius:18))
            .overlay(alignment:.top){Feedback(w:w).padding(.top,12)}
    }
}
