import AppKit
let app=NSApplication.shared
let host=Host()
app.delegate=host
app.setActivationPolicy(.regular)
app.run()
