import SwiftUI

@main
struct SysMonitorApp: App {
    @StateObject var m = Monitor()
    var body: some Scene {
        MenuBarExtra {
            ContentView(m: m)
        } label: {
            Image(nsImage: menuBarImage(m))
        }
        .menuBarExtraStyle(.window)
    }
}
