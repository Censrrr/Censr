import SwiftUI
import AppKit
import UniformTypeIdentifiers

class Workspace:ObservableObject {
    private struct PixelBox:Hashable { let x, y, w, h:Int }
    private var toneCache:[PixelBox:MaskTone]=[:]
    @Published var image:CGImage { didSet { toneCache.removeAll() } }
    func maskTone(for box:CGRect)->MaskTone {
        let b=box.integral
        let key=PixelBox(x:Int(b.minX),y:Int(b.minY),w:Int(b.width),h:Int(b.height))
        if let cached=toneCache[key] {return cached}
        let tone=MaskTone.sample(for:b,in:image)
        toneCache[key]=tone
        return tone
    }
    @Published var marks:[Mark]=[]
    @Published var history:[[Mark]]=[]
    @Published var source="示例 · 预设标注"
    @Published var engine="预设标注"
    @Published var inspector=true
    @Published var hover:UUID?
    @Published var info=false
    @Published var feedbackKey=UUID()
    @Published var status="" {didSet{feedbackKey=UUID()}}
    @Published private var noteKeys:[String]=[]
    @Published private(set) var language:Language
    private(set) var tr:Translations
    private let preferences:UserDefaults
    private let resourceRoot:URL?
    var notice:String {tr.notes(noteKeys)}
    var sourceTitle:String {tr(source.components(separatedBy:" · ").first ?? source)}
    func selectLanguage(_ choice:Language) {
        guard language != choice else{return}
        tr=Translations(choice,root:resourceRoot)
        language=choice
        preferences.set(choice.rawValue,forKey:"interfaceLanguage")
        status=""
        host?.updateLanguage()
    }

    @Published var busy=false
    @Published var original=false
    @Published var draw=false
    @Published var focus:UUID?
    @Published var keyIndex:Int
    @Published var keyOK=false
    @Published var limits:[Int]
    @Published var policy:[String:Int]
    weak var host:Host?
    private var ticket=UUID()
    @Published var visionModel:VisionModel = .primary
    @Published var audience:Audience = .everyone
    @Published private(set) var advice:SceneAdvice?
    @Published private(set) var visionIssue:VisionIssue?
    @Published private(set) var reviewing=false
    @Published private(set) var inferring=false
    // Suggestions are transient. A credential warning belongs to the current image.
    private var credentialBoxes:[UUID:CGRect]=[:]
    private var reviewID=UUID()
    private var reviewTask:Task<Void,Never>?
    var eligible:[Mark] {
        marks.filter{!$0.manual && !$0.fixed && !$0.selected && (policy[$0.type] ?? 0)==0}
    }
    var suggested:[Mark] {eligible.filter{advice?.suggestions.contains($0.id)==true}}
    func hint(_ m:Mark)->String {
        if let advice,let reason=advice.explanation(for:m.id) {
            return "AI · "+tr(advice.action(m.id))+" · "+tr(reason)+" · "+tr.hint(m)
        }
        return tr.hint(m)
    }
    func clearReview(){
        reviewID=UUID();reviewTask?.cancel();reviewTask=nil
        reviewing=false;inferring=false;advice=nil;visionIssue=nil
    }
    func reviewScene(){
        guard !busy else{return}
        clearReview()
        original=false;draw=false;reviewing=true
        let id=reviewID, image=self.image, snapshot=marks, candidates=eligible
        let client=LocalVision(model:visionModel,audience:audience)
        preferences.set(visionModel.rawValue,forKey:"visionModel")
        preferences.set(audience.rawValue,forKey:"audience")
        reviewTask=Task { @MainActor [weak self] in
            do {
                let result=try await client.run(image,snapshot,candidates) { @MainActor [weak self] in
                    if self?.reviewID==id {self?.inferring=true}
                }
                guard let self,self.reviewID==id else{return}
                self.acceptReview(result)
            } catch {
                guard let self,self.reviewID==id else{return}
                self.visionIssue=(error as? VisionIssue) ?? .unavailable
            }
            self?.reviewing=false;self?.inferring=false;self?.reviewTask=nil
        }
    }
    func acceptReview(_ result:SceneAdvice) {
        var review=result
        // Only add unselected proposals. Never replace the original or a user decision.
        review.additions.removeAll { mark in
            if policy[mark.type]==2 {
                review.purposes.removeValue(forKey:mark.id)
                review.suggestions.remove(mark.id)
                return true
            }
            return false
        }
        for i in review.additions.indices where policy[review.additions[i].type]==1 {
            review.additions[i].selected=true
        }
        if !review.additions.isEmpty {
            history=Array(history.suffix(39))+[marks]
            marks.insert(contentsOf:review.additions,at:0)
            focus=nil
        }
        for mark in marks where review.purposes[mark.id] == .credential {
            credentialBoxes[mark.id]=mark.box
        }
        advice=review
    }
    func applyAdvice(){
        let ids=suggested.map{$0.id}
        guard !ids.isEmpty else{return}
        group(ids,true)
    }
    var details:String { [sourceTitle,tr(engine),"\(image.width) × \(image.height)"].joined(separator:" · ") }
    var chosen:Int {marks.filter{$0.selected}.count}
    var size:CGSize {CGSize(width:image.width,height:image.height)}
    var shortcut:String {["⌘⇧2","⌘⇧6","⌃⌥S"][keyIndex]}
    init(preferences:UserDefaults = .standard, resourceRoot:URL? = Bundle.main.resourceURL){
        let requested=Language(rawValue:preferences.string(forKey:"interfaceLanguage") ?? "") ?? .system
        self.preferences=preferences
        keyIndex=preferences.integer(forKey:"shortcut")
        limits=preferences.array(forKey:"thresholds") as? [Int] ?? [20,60,90]
        policy=preferences.dictionary(forKey:"rules") as? [String:Int] ?? [:]
        self.resourceRoot=resourceRoot
        language=requested
        tr=Translations(requested,root:resourceRoot)
        visionModel=VisionModel(rawValue:preferences.string(forKey:"visionModel") ?? "") ?? .primary
        audience=Audience(rawValue:preferences.string(forKey:"audience") ?? "") ?? .everyone
        let pair=sample();image=pair.0;marks=pair.1
        if limits.count != 3 || !limits.allSatisfy({(0...100).contains($0)}) {limits=[20,60,90]}
        if !(0...2).contains(keyIndex){keyIndex=0}
        defaults()
    }
    func apply(_ m:Mark)->Bool {
        switch policy[m.type] ?? 0 {
        case 1:return true
        case 2:return false
        default:return !m.discovered && m.score>=limits[m.risk.rawValue]
        }
    }
    func defaults(){
        for i in marks.indices where !marks[i].manual && !marks[i].fixed { marks[i].selected=apply(marks[i]) }
    }
    func store(){
        clearReview()
        preferences.set(limits,forKey:"thresholds")
        preferences.set(policy,forKey:"rules")
        defaults();status=""
    }
    func reset(){credentialBoxes.removeAll();clearReview();hover=nil;status="";history=[]; original=false; draw=false;focus=nil; noteKeys=[];busy=false;ticket=UUID()}
    func demo(profile:Bool=false){
        guard !busy else{return}
        reset();let pair=sample(profile:profile);image=pair.0;marks=pair.1;defaults()
        engine="预设标注";source="示例 · 预设标注";status=""
    }
    func remember(){if reviewing {clearReview()};history=Array(history.suffix(39))+[marks]; original=false;status=""}
    func undo(){
        guard !busy,let state=history.popLast() else{return}
        clearReview();marks=state;focus=nil;original=false;status=tr("已撤销")
    }
    func toggle(_ id:UUID){
        guard !busy,let i=marks.firstIndex(where:{$0.id==id}) else{return}
        remember();focus=id;marks[i].selected.toggle();marks[i].fixed=true
    }
    func group(_ ids:[UUID],_ on:Bool){
        guard !busy else{return}
        remember();focus=nil
        for i in marks.indices where ids.contains(marks[i].id) {marks[i].selected=on;marks[i].fixed=true}
    }
    func manual(_ box:CGRect){
        let r=box.integral.intersection(CGRect(origin:.zero,size:size))
        guard r.width>=3,r.height>=3,!busy else{return}
        remember()
        let m=Mark(type:"手动区域",risk:.high,score:100,reason:"由你手动画出",box:r,manual:true,fixed:true)
        marks.append(m);focus=m.id;draw=false
    }
    func remove(_ id:UUID) {
        guard !busy,marks.contains(where:{$0.id==id && $0.manual}) else{return}
        remember();marks.removeAll{$0.id==id};hover=nil;focus=nil
    }
    func adjust(_ id:UUID,_ amount:CGFloat) {
        guard !busy,let i=marks.firstIndex(where:{$0.id==id}) else{return}
        let b=marks[i].box.insetBy(dx:-amount,dy:-amount).intersection(CGRect(origin:.zero,size:size))
        guard b.width>4,b.height>4 else{return}
        remember();marks[i].box=b;marks[i].fixed=true;marks[i].selected=true
    }
    func open(){
        guard !busy else{return}
        let p=NSOpenPanel();p.allowedContentTypes=[.png,.jpeg,.heic,.tiff];p.allowsMultipleSelection=false
        if p.runModal() == .OK,let u=p.url{load(u)}
    }
    func load(_ url:URL){
        guard !busy else{return}
        guard let data=try? Data(contentsOf:url,options:.mappedIfSafe) else {status=tr("无法读取图片");return}
        ingest(data)
    }
    func paste(){
        guard !busy else{return}
        let pb=NSPasteboard.general
        if let d=pb.data(forType:.png) ?? pb.data(forType:.tiff){ingest(d)}
        else if let a=pb.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL],let u=a.first {load(u)}
        else {status=tr("剪贴板中没有可用的图片")}
    }
    func ingest(_ data:Data,quick:Bool=false){
        guard !busy else{return}
        guard let pic=decode(data) else {status=tr("无法读取，请使用 4000 万像素以内的单张静态图片");return}
        reset();marks=[];image=pic;source=quick ? "选区截图" : "导入图片"
        analyze(quick:quick)
    }
    func analyze(quick:Bool=false,verify:Bool=false){
        guard !busy else{return}
        if !verify {clearReview()}
        original=false;draw=false;focus=nil;hover=nil
        let img:CGImage
        if verify {
            guard let out=render(image,marks) else {status=tr("无法生成待检查图片");return}
            img=out
        } else {img=image}
        busy=true;status=verify ? tr("正在检查处理后的图片…") : tr("正在本机分析…")
        let current=UUID();ticket=current
        DispatchQueue.global(qos:.userInitiated).async {
            var detector=Detector(img)
            let result=detector.run(img)
            DispatchQueue.main.async { [weak self] in
                guard let s=self,s.ticket==current else{return}
                s.busy=false
                let warnings=s.tr.notes(result.notes)
                if verify {
                    let findings=result.marks.filter{$0.risk != .low}
                    s.status=s.tr("复查发现 %ld 个中高风险候选",findings.count)
                    let a=NSAlert();a.messageText=s.status
                    a.informativeText=([s.tr(result.engine),warnings,findings.map{s.tr.category($0.type)}.joined(separator:s.tr.language == .english ? ", " : "、"),s.tr("复查也可能漏检。请检查图片边缘和你选择保留的内容。")].filter{!$0.isEmpty}).joined(separator:"\n")
                    a.addButton(withTitle:s.tr("返回编辑"))
                    if !findings.isEmpty {a.addButton(withTitle:s.tr("添加为手动遮挡"))}
                    if a.runModal() == .alertSecondButtonReturn {
                        s.remember()
                        for var f in findings {f.manual=true;f.fixed=true;f.selected=true;f.type="复查 · "+f.type;s.marks.append(f)}
                    }
                    return
                }
                s.acceptScan(result)
                if quick {s.host?.preview()}
            }
        }
    }
    func acceptScan(_ result:Scan){
        engine=result.engine
        noteKeys=result.notes
        // A failed detector must not discard earlier masks, even if another
        // detector succeeded (e.g. the QR pass returned a region).
        func unavailable(_ mark:Mark)->Bool {
            if mark.type=="人脸" {return result.notes.contains("人脸未检查")}
            if mark.type=="二维码" {return result.notes.contains("二维码未检查")}
            return result.lines==0 || result.engine=="手动模式"
        }
        let retained=marks.filter { mark in
            mark.fixed || mark.manual || credentialBoxes[mark.id] != nil || unavailable(mark)
        }
        let additions=result.marks.filter { m in
            !retained.contains { old in
                let overlap=m.box.intersection(old.box)
                return old.type==m.type && overlap.width*overlap.height>0.55*m.box.width*m.box.height
            }
        }
        if retained.count != marks.count || !additions.isEmpty {
            if !marks.isEmpty {history=[]}
            marks=retained+additions.map { item in
                var mark=item
                mark.selected=apply(mark)
                return mark
            }
        }
        if source.contains("示例") && result.lines>0 {source="示例 · 本机识别"}
        if retained.contains(where:unavailable) {status=tr("分析未完成，保留已有标注")}
        else {status=marks.isEmpty ? tr("未发现匹配项，请手动检查") : ""}
    }
    var hasVisibleCredential:Bool {
        let covered=marks.filter(\.selected).map{$0.box.integral}
        func exposed(_ box:CGRect)->Bool { !covered.contains{$0.contains(box.integral)} }
        return marks.contains{!$0.selected && $0.risk == .high && exposed($0.box)}
            || credentialBoxes.values.contains(where:exposed)
    }
    var exportWarnings:[String] {
        [chosen==0 ? tr("未选择任何遮挡区域。") : "",
         hasVisibleCredential ? tr("有高风险区域仍然可见。") : "",
         reviewing ? tr("AI 分析尚未完成，当前图片可能仍有遗漏。") : "",
         notice].filter{!$0.isEmpty}
    }
    func export(copy:Bool){
        guard !busy else{return}
        original=false
        let warnings=exportWarnings
        if !warnings.isEmpty {
            let a=NSAlert();a.messageText=tr("确认分享这张图？")
            a.informativeText=warnings.joined(separator:"\n")
            a.addButton(withTitle:tr("返回检查"));a.addButton(withTitle:copy ? tr("仍然复制") : tr("仍然保存"))
            guard a.runModal() == .alertSecondButtonReturn else{return}
        }
        guard let out=render(image,marks),let data=png(out) else{status=tr("生成图片失败");return}
        if copy {
            let p=NSPasteboard.general
            p.prepareForNewContents(with:.currentHostOnly)
            status=p.setData(data,forType:.png) ? tr("已复制处理后的 PNG") : tr("复制失败")
        } else {
            let p=NSSavePanel();p.allowedContentTypes=[.png];p.nameFieldStringValue="Censr-\(Int(Date().timeIntervalSince1970)).png"
            if p.runModal() == .OK,let url=p.url{
                do {try data.write(to:url,options:.atomic);status=tr("已保存 PNG")} catch {status=tr("保存失败，请检查文件权限")}
            }
        }
    }
}
