import SwiftUI

@main
struct SysMonitorApp: App {
    @StateObject var m = Monitor()
    @AppStorage("speedUnit") var speedUnit = "MBps"
    var body: some Scene {
        MenuBarExtra {
            ContentView(m: m)
        } label: {
            let _ = speedUnit
            Image(nsImage: menuBarImage(m))
        }
        .menuBarExtraStyle(.window)
    }
}
