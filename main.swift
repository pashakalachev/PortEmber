import SwiftUI
import ServiceManagement

final class Controller: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let model=Model()
    let pop=NSPopover()
    var status:NSStatusItem!
    var height: CGFloat=0
    let message=Notification.Name("io.github.pashakalachev.PortEmber.reopen")
    func applicationDidFinishLaunching(_ n:Notification) {
        let identifier=Bundle.main.bundleIdentifier!
        if NSRunningApplication.runningApplications(withBundleIdentifier:identifier).contains(where:{$0.processIdentifier != getpid() && !$0.isTerminated}) {
            DistributedNotificationCenter.default().postNotificationName(message,object:nil,userInfo:nil,deliverImmediately:true)
            NSApp.terminate(nil); return
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(reopen),name:message,object:nil)
        status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        guard let button=status.button else { return }
        button.image=rackMark(17)
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize:12,weight:.medium)
        button.action = #selector(toggle)
        button.target=self
        button.setAccessibilityLabel("PortEmber servers")
        pop.behavior = .transient
        pop.animates=false
        pop.appearance=NSAppearance(named:.darkAqua)
        pop.delegate=self
        model.resize={ [weak self] h in
            DispatchQueue.main.async {
                guard let self=self else { return }
                let size=NSSize(width:462,height:h)
                self.pop.contentViewController?.preferredContentSize=size
                self.pop.contentSize=size
            }
        }
        model.onUpdate={ [weak self] in self?.updateButton() }
        updateButton()
        let workspace=NSWorkspace.shared.notificationCenter
        for (name,label,icon) in [
            (NSWorkspace.screensDidSleepNotification,"Displays went to sleep","display"),
            (NSWorkspace.screensDidWakeNotification,"Displays woke","sun.max"),
            (NSWorkspace.willSleepNotification,"Mac preparing to sleep","moon.fill"),
            (NSWorkspace.didWakeNotification,"Mac woke","sunrise.fill")
        ] {
            workspace.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in
                self?.model.log(label,icon)
                if name==NSWorkspace.didWakeNotification { self?.model.refresh() }
            }
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(appearanceChanged),name:Notification.Name("AppleInterfaceThemeChangedNotification"),object:nil)
        model.schedule()
        model.refresh()
        DispatchQueue.main.asyncAfter(deadline:.now()+1) { self.model.refresh() }
        if CommandLine.arguments.contains("--enable-login") && model.login != .enabled { model.setLogin(true) }
        if CommandLine.arguments.contains("--show") { DispatchQueue.main.asyncAfter(deadline:.now()+0.4) { self.show() } }
    }
    @objc func appearanceChanged(_ n:Notification) {
        DispatchQueue.main.async {
            let dark=UserDefaults.standard.string(forKey:"AppleInterfaceStyle")=="Dark"
            self.model.log(dark ? "Dark Mode enabled" : "Light Mode enabled","circle.lefthalf.filled")
        }
    }
    func updateButton() {
        let count=model.all.count
        let dev=model.all.filter(\.dev).count
        status.button?.title=model.showCount ? " \(count)" : ""
        status.button?.toolTip="PortEmber  ·  \(count) listeners  ·  \(dev) dev"
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool { show(); return true }
    @objc func reopen(_ n:Notification) { DispatchQueue.main.async { self.show() } }
    @objc func toggle() { if pop.isShown { pop.performClose(nil) } else { show() } }
    func show() {
        guard let button=status?.button, !pop.isShown else { return }
        let available=button.window?.screen?.visibleFrame.height ?? 780
        let h=min(698,max(440,available-32))
        if h != height || pop.contentViewController == nil {
            height=h
            let dashboard=Dashboard(model:model,height:h)
            let host=NSHostingController(rootView:dashboard)
            host.sizingOptions=[]
            host.preferredContentSize=NSSize(width:462,height:dashboard.fittedHeight)
            pop.contentViewController=host
            pop.contentSize=host.preferredContentSize
        }
        model.visible=true
        NSApp.activate(ignoringOtherApps:true)
        pop.show(relativeTo:button.bounds,of:button,preferredEdge:.minY)
        pop.contentViewController?.view.window?.makeKey()
        pop.contentViewController?.view.window?.makeFirstResponder(nil)
    }
    func popoverDidClose(_ n:Notification) {
        model.visible=false
        model.pending=nil
        model.settings=false
        model.notice=""
    }
}

let app=NSApplication.shared
app.setActivationPolicy(.accessory)
let controller=Controller()
app.delegate=controller
app.run()
