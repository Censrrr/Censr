import AppKit
import SwiftUI
import Carbon.HIToolbox

class Host:NSObject,NSApplicationDelegate {
    let w=Workspace()
    var window:NSWindow!
    var panel:NSPanel?
    var item:NSStatusItem!
    var hot:EventHotKeyRef?
    var capturing=false
    var shotItem:NSMenuItem!
    func applicationDidFinishLaunching(_ notification: Notification) {
        w.host=self
        w.demo(profile:true)
        let win=NSWindow(contentRect:NSRect(x:0,y:0,width:1130,height:745),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        win.isReleasedWhenClosed=false;win.title="Censr";win.titleVisibility = .hidden
        win.titlebarAppearsTransparent=true
        win.isOpaque=false; win.backgroundColor = .clear
        win.toolbarStyle = .unified;win.titlebarSeparatorStyle = .none
        let toolbar=NSToolbar(identifier:"Censr.Toolbar")
        toolbar.delegate=self;toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization=false
        win.toolbar=toolbar
        let surface=NSVisualEffectView(frame:win.contentView!.bounds)
        surface.material = .sidebar
        surface.blendingMode = .behindWindow
        surface.state = .followsWindowActiveState
        win.contentView=surface
        let content=NSHostingView(rootView:Editor(w:w))
        content.translatesAutoresizingMaskIntoConstraints=false
        content.sizingOptions=[]
        surface.addSubview(content)
        let guide=win.contentLayoutGuide as! NSLayoutGuide
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo:guide.topAnchor),
            content.leadingAnchor.constraint(equalTo:guide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo:guide.trailingAnchor),
            content.bottomAnchor.constraint(equalTo:guide.bottomAnchor)
        ])
        let screen=NSScreen.main?.visibleFrame ?? CGRect(x:0,y:0,width:1200,height:800)
        win.minSize=NSSize(width:782,height:555)
        win.setContentSize(NSSize(width:min(screen.width-32,1088),height:min(screen.height-32,704)))
        win.center();window=win
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.button?.image=NSImage(systemSymbolName:"shield.lefthalf.filled",accessibilityDescription:"Censr")
        updateLanguage()
        var event=EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{_,_,_ in
            DispatchQueue.main.async { (NSApp.delegate as? Host)?.capture() }
            return noErr
        },1,&event,nil,nil)
        register();show()
    }
    @objc func changeLanguage(_ sender:NSMenuItem) {
        if let code=sender.representedObject as? String,let lang=Language(rawValue:code){w.selectLanguage(lang)}
    }
    private func updateCaptureLabel() {
        shotItem.title=w.tr("选区截图")+(w.keyOK ? "    "+w.shortcut : "")
    }
    func updateLanguage() {
        let top=NSMenu(), app=NSMenu()
        top.addItem(NSMenuItem());top.items.first!.submenu=app
        app.addItem(withTitle:w.tr("显示 Censr"),action:#selector(show),keyEquivalent:"1").target=self
        app.addItem(.separator())
        app.addItem(withTitle:w.tr("隐藏 Censr"),action:#selector(NSApplication.hide(_:)),keyEquivalent:"h")
        app.addItem(withTitle:w.tr("退出 Censr"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        let file=NSMenu(title:w.tr("文件")), edit=NSMenu(title:w.tr("编辑"))
        for m in [file,edit] {let parent=NSMenuItem();parent.submenu=m;top.addItem(parent)}
        file.addItem(withTitle:w.tr("打开图片…"),action:#selector(openPhoto),keyEquivalent:"o").target=self
        file.addItem(withTitle:w.tr("打开 AI 示例"),action:#selector(loadAISample),keyEquivalent:"").target=self
        file.addItem(withTitle:w.tr("打开示例"),action:#selector(loadExample),keyEquivalent:"").target=self
        file.addItem(withTitle:w.tr("保存 PNG…"),action:#selector(savePhoto),keyEquivalent:"s").target=self
        file.addItem(.separator())
        file.addItem(withTitle:w.tr("关闭窗口"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        edit.addItem(withTitle:w.tr("撤销"),action:#selector(undoEdit),keyEquivalent:"z").target=self
        edit.addItem(withTitle:w.tr("复制成品"),action:#selector(copyPhoto),keyEquivalent:"c").target=self
        edit.addItem(withTitle:w.tr("粘贴图片"),action:#selector(pastePhoto),keyEquivalent:"v").target=self
        edit.addItem(withTitle:w.tr("显示或隐藏检查栏"),action:#selector(toggleInspector),keyEquivalent:"i").target=self
        let options=NSMenu(title:w.tr("语言"))
        for choice in Language.allCases {
            let label = choice == .system ? w.tr("跟随系统") : choice == .english ? "English" : "简体中文"
            let option=options.addItem(withTitle:label,action:#selector(changeLanguage(_:)),keyEquivalent:"")
            option.target=self;option.representedObject=choice.rawValue
            option.state=w.language==choice ? .on:.off
        }
        let selector=NSMenuItem(title:w.tr("语言"),action:nil,keyEquivalent:"")
        selector.submenu=options
        app.insertItem(selector,at:1)
        NSApp.mainMenu=top
        let menu=NSMenu()
        shotItem=menu.addItem(withTitle:w.tr("选区截图"),action:#selector(capture),keyEquivalent:"");shotItem.target=self
        menu.addItem(withTitle:w.tr("展开检查"),action:#selector(show),keyEquivalent:"").target=self
        menu.addItem(.separator())
        menu.addItem(withTitle:w.tr("退出 Censr"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.menu=menu
        updateCaptureLabel()
        for entry in window.toolbar?.items ?? [] {
            entry.label=entry.itemIdentifier==Self.input ? w.tr("截图与导入"):w.tr("显示与导出")
        }
        panel?.title=w.tr("Censr · 截图预览")
        if panel?.isVisible == true {panel?.close();preview()}
    }
    func register() {
        if let k=hot {UnregisterEventHotKey(k);hot=nil}
        let code=[kVK_ANSI_2,kVK_ANSI_6,kVK_ANSI_S][w.keyIndex]
        let modifiers=w.keyIndex==2 ? controlKey|optionKey : cmdKey|shiftKey
        let key=EventHotKeyID(signature:0x434E5352,id:1)
        let result=RegisterEventHotKey(UInt32(code),UInt32(modifiers),key,GetApplicationEventTarget(),0,&hot)
        w.keyOK=result==noErr
        updateCaptureLabel()
        UserDefaults.standard.set(w.keyIndex,forKey:"shortcut")
        if !w.keyOK {w.status=w.tr("快捷键已被使用，请在偏好中更改")}
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool { show();return true }
    @objc func show(){
        panel?.close();panel=nil
        NSApp.activate(ignoringOtherApps:true)
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func capture(){
        guard !capturing,!w.busy else{return}
        guard CGPreflightScreenCaptureAccess() else {
            show()
            if !CGRequestScreenCaptureAccess(){
                let alert=NSAlert();alert.messageText=w.tr("选区截图需要屏幕录制权限")
                alert.informativeText=w.tr("可在系统设置的「隐私与安全性」中允许 Censr 录制屏幕，然后重新打开应用。也可暂时使用系统截图，按 ⌃⇧⌘4 后在这里按 ⌘V。")
                alert.addButton(withTitle:w.tr("知道了"));alert.runModal()
            } else {w.status=w.tr("权限已更新，请再次截图。若仍无效，请重新打开应用。")}
            return
        }
        panel?.close();panel=nil;window.orderOut(nil);capturing=true
        DispatchQueue.global(qos:.userInitiated).asyncAfter(deadline:.now()+0.22) {
            let fm=FileManager.default
            let directory=fm.temporaryDirectory.appendingPathComponent("censr-"+UUID().uuidString,isDirectory:true)
            let url=directory.appendingPathComponent("area.png")
            var data:Data?
            do {
                try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
                defer { try? fm.removeItem(at:directory) }
                let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/sbin/screencapture")
                p.arguments=["-i","-s","-x","-t","png",url.path]
                try p.run();p.waitUntilExit()
                if p.terminationStatus==0 {data=try? Data(contentsOf:url)}
            } catch {}
            let result=data
            DispatchQueue.main.async{
                self.capturing=false
                if let d=result {
                    self.w.ingest(d,quick:true)
                    if !self.w.busy {self.show()}
                    else {self.item.button?.toolTip=self.w.tr("正在本机识别")}
                } else {self.show();self.w.status=self.w.tr("已取消或截图失败，可使用系统截图后粘贴")}
            }
        }
    }
    func preview(){
        item.button?.toolTip="Censr"
        guard !window.isVisible,let image=render(w.image,w.marks) else{show();return}
        let v=NSHostingView(rootView:Preview(w:w,pic:image))
        let p=NSPanel(contentRect:CGRect(origin:.zero,size:v.fittingSize),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        p.isReleasedWhenClosed=false;p.isFloatingPanel=true;p.hidesOnDeactivate=false
        p.title=w.tr("Censr · 截图预览");p.level = .floating
        p.isOpaque=false;p.backgroundColor = .clear;p.hasShadow=true
        p.isMovableByWindowBackground=true
        let backing=NSVisualEffectView(frame:v.frame)
        backing.blendingMode = .behindWindow; backing.material = .popover; backing.state = .active
        backing.wantsLayer=true;backing.layer?.cornerRadius=18;backing.layer?.masksToBounds=true
        p.contentView=backing
        v.frame=backing.bounds;v.autoresizingMask=[.width,.height];backing.addSubview(v)
        let bounds=(NSScreen.screens.first{$0.frame.contains(NSEvent.mouseLocation)} ?? NSScreen.main)?.visibleFrame ?? .zero
        p.setFrameOrigin(NSPoint(x:bounds.maxX-p.frame.width-20,y:bounds.minY+18));panel=p;p.orderFrontRegardless()
    }
}

extension Host:NSToolbarDelegate {
    @objc func openPhoto(){show();w.open()}
    @objc func loadAISample(){show();w.demo(profile:true)}
    @objc func loadExample(){show();w.demo()}
    @objc func savePhoto(){w.export(copy:false)}
    @objc func undoEdit(){show();w.undo()}
    @objc func copyPhoto(){w.export(copy:true)}
    @objc func pastePhoto(){show();w.paste()}
    @objc func toggleInspector(){w.inspector.toggle()}

    private static let input=NSToolbarItem.Identifier("Censr.Import")
    private static let output=NSToolbarItem.Identifier("Censr.Export")
    func toolbarDefaultItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        [Self.input,.flexibleSpace,Self.output]
    }
    func toolbarAllowedItemIdentifiers(_ toolbar:NSToolbar)->[NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }
    func toolbar(_ toolbar:NSToolbar,itemForItemIdentifier id:NSToolbarItem.Identifier,willBeInsertedIntoToolbar flag:Bool)->NSToolbarItem? {
        guard id==Self.input || id==Self.output else{return nil}
        let item=NSToolbarItem(itemIdentifier:id)
        item.label=id==Self.input ? w.tr("截图与导入"):w.tr("显示与导出")
        item.autovalidates=false
        if id==Self.input {
            item.view=NSHostingView(rootView:InputTools(w:w).frame(width:106,height:32))
        } else {
            item.view=NSHostingView(rootView:OutputTools(w:w).frame(width:195,height:32))
        }
        return item
    }
}
