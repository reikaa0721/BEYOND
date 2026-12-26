import SwiftUI
@main struct Beyond: App {
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 20) {
                    Text("BEYOND").tracking(8).font(.title2)
                    Text("Reality is only the beginning.").font(.footnote)
                }.foregroundStyle(.white)
            }
        }
    }
}
