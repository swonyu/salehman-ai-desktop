import SwiftUI

/// The app's shared dark gradient + soft neutral glows. State-free so SwiftUI
/// keeps it stable across body redraws, and `drawingGroup()`-cached. Promoted out
/// of ContentView so every tab shares one cheap background instead of each
/// drawing its own glows.
struct BackgroundView: View {

    private var glows: some View {
        ZStack {
            Circle().fill(Color.white.opacity(0.05)).frame(width: 480).blur(radius: 90)
                .offset(x: -220, y: -260)
            Circle().fill(Color.white.opacity(0.035)).frame(width: 420).blur(radius: 90)
                .offset(x: 260, y: 300)
        }
        .drawingGroup()
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Theme.bgTop, Theme.bgBottom],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            glows
        }
        .ignoresSafeArea()
    }
}
