import SwiftUI

struct OnboardingView: View {
    let onDone: () -> Void
    @State private var page = 0
    @State private var ctaHover = false

    @State private var appeared = ProcessInfo.processInfo.arguments.contains("--qa")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Page: Identifiable {
        let id = UUID()
        let icon: String
        let eyebrow: String
        let title: String
        let body: String
    }

    private let pages: [Page] = [
        .init(icon: "sparkles", eyebrow: "WELCOME",
              title: "Meet Salehman",
              body: "Explore the desktop workspace, take notes and try a local model."),
        .init(icon: "lock.shield.fill", eyebrow: "PRIVACY",
              title: "Local storage",
              body: "Notes and chat history use local storage. A model server you enable can read the prompts you send."),
        .init(icon: "brain.head.profile", eyebrow: "YOUR MODEL",
              title: "Optional local models",
              body: "To use chat, start a compatible model server on this Mac and set STUDY_LOCAL_MODELS=1 before launch."),
        .init(icon: "wrench.and.screwdriver.fill", eyebrow: "CAPABILITIES",
              title: "Document tools",
              body: "Search imported documents, capture a note or add a task. Shell commands and web search are disabled."),
    ]

    private var isLast: Bool { page == pages.count - 1 }

    var body: some View {
        ZStack {
            DS.Gradient.bgVertical
                .ignoresSafeArea()

            Circle()
                .fill(DS.Palette.accent.opacity(0.18))
                .frame(width: 340, height: 340)
                .blur(radius: 100)
                .offset(y: -130)
                .allowsHitTesting(false)
            Circle()
                .fill(DS.Palette.accent.opacity(0.07))
                .frame(width: 260, height: 260)
                .blur(radius: 90)
                .offset(x: 150, y: 180)
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                Spacer()

                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(DS.Gradient.brand)
                        .frame(width: 88, height: 88)
                        .dsShadow(DS.Elevation.accentGlow(0.5))

                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.04)],
                                                       startPoint: .top, endPoint: .bottom),
                                        lineWidth: 1)
                        )

                    if reduceMotion {

                        Image(systemName: pages[page].icon)
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                    } else {
                        KeyframeAnimator(initialValue: CGFloat(1.0), trigger: page) { scale in
                            Image(systemName: pages[page].icon)
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(.white)
                                .scaleEffect(scale)
                                .contentTransition(.symbolEffect(.replace))
                        } keyframes: { _ in
                            KeyframeTrack {
                                LinearKeyframe(0.55, duration: 0.07)
                                SpringKeyframe(1.18, duration: 0.28, spring: .snappy)
                                SpringKeyframe(1.0, duration: 0.22, spring: .bouncy)
                            }
                        }
                    }
                }
                .padding(.bottom, 26)

                Eyebrow(text: pages[page].eyebrow)
                    .padding(.bottom, 10)
                    .id("eyebrow\(page)")
                    .transition(.opacity)

                Text(pages[page].title)
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .id("title\(page)")
                    .transition(.opacity)

                Text(pages[page].body)
                    .font(.system(size: 15))
                    .foregroundStyle(.white.opacity(0.76))
                    .multilineTextAlignment(.center)
                    .lineSpacing(3)
                    .frame(maxWidth: 400)
                    .padding(.top, 12)
                    .id("body\(page)")
                    .transition(.opacity)

                Spacer()

                HStack(spacing: 8) {
                    ForEach(pages.indices, id: \.self) { i in
                        Capsule()
                            .fill(i == page ? DS.Palette.accent : Color.white.opacity(0.22))
                            .frame(width: i == page ? 22 : 7, height: 7)
                    }
                }
                .animation(DS.Motion.smooth, value: page)
                .padding(.bottom, 26)

                HStack {
                    Button("Back") { withAnimation(DS.Motion.smooth) { page -= 1 } }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .opacity(page > 0 ? 1 : 0)
                        .animation(DS.Motion.smooth, value: page > 0)
                        .disabled(page == 0)

                    Spacer()

                    Button {
                        if isLast { onDone() }
                        else { withAnimation(DS.Motion.smooth) { page += 1 } }
                    } label: {

                        HStack(spacing: 8) {
                            Text(isLast ? "Get Started" : "Next")
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white)
                            ZStack {
                                Circle()
                                    .fill(Color.white.opacity(ctaHover ? 0.20 : 0.12))
                                    .frame(width: 26, height: 26)
                                    .scaleEffect(ctaHover ? 1.08 : 1.0)
                                Image(systemName: isLast ? "checkmark" : "chevron.right")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .contentTransition(.symbolEffect(.replace))
                                    .animation(DS.Motion.smooth, value: isLast)
                                    .offset(x: ctaHover && !isLast ? 1.5 : 0,
                                            y: ctaHover && !isLast ? -1 : 0)
                            }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 11)
                        .background(DS.Gradient.brand, in: Capsule())
                        .dsShadow(DS.Elevation.accentGlow(ctaHover ? 0.62 : 0.4))
                        .scaleEffect(ctaHover ? 1.035 : 1)
                        .brightness(ctaHover ? 0.06 : 0)
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                    .onHover { hovering in withAnimation(DS.Motion.magnetic) { ctaHover = hovering } }
                }

                Button("Skip") { onDone() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12))

                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.top, 14)
            }
            .padding(44)

            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 16)
        }
        .frame(width: 540, height: 600)
        .onAppear { withAnimation(DS.Motion.smooth) { appeared = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Welcome to Salehman, step \(page + 1) of \(pages.count)")
    }
}
