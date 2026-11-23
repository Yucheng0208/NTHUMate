import SwiftUI

/// Opening animation shown while the first data loads.
/// The icon springs in with a pulsing ring, then the title and a progress bar with the current step appear.
/// It stays at least `minimum` seconds (so it never just flashes) and at most `maximum` (slow networks).
struct LaunchGate<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @ViewBuilder var content: () -> Content

    @State private var showLaunch = true
    @State private var started = Date()
    private let minimum: TimeInterval = 1.2
    private let maximum: TimeInterval = 6

    var body: some View {
        ZStack {
            content()
                .opacity(showLaunch ? 0 : 1)
            if showLaunch {
                LaunchView()
                    .transition(.opacity.combined(with: .scale(scale: 1.04)))
                    .zIndex(1)
            }
        }
        // Hide the window toolbar (title, sidebar and + buttons) while the animation plays.
        .toolbar(showLaunch ? .hidden : .visible, for: .windowToolbar)
        .onAppear {
            started = Date()
            if model.launchFinished { showLaunch = false }
        }
        .onChange(of: model.launchFinished) { _, done in if done { finish() } }
        .task {
            try? await Task.sleep(nanoseconds: UInt64(maximum * 1_000_000_000))
            finish()
        }
    }

    private func finish() {
        guard showLaunch else { return }
        let wait = max(0, minimum - Date().timeIntervalSince(started))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            withAnimation(.easeInOut(duration: 0.45)) { showLaunch = false }
        }
    }
}

struct LaunchView: View {
    @EnvironmentObject private var model: AppModel
    @State private var appeared = false
    @State private var pulse = false

    var body: some View {
        let accent = model.theme.accent
        ZStack {
            LinearGradient(colors: [accent.opacity(0.16), Color(nsColor: .windowBackgroundColor)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(spacing: 22) {
                ZStack {
                    Circle()
                        .stroke(accent.opacity(0.35), lineWidth: 2)
                        .frame(width: 168, height: 168)
                        .scaleEffect(pulse ? 1.25 : 0.9)
                        .opacity(pulse ? 0 : 0.9)
                    Circle()
                        .fill(accent.opacity(0.10))
                        .frame(width: 150, height: 150)
                        .scaleEffect(appeared ? 1 : 0.6)
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: 128, height: 128)
                        .shadow(color: accent.opacity(0.35), radius: 18, y: 8)
                        .scaleEffect(appeared ? 1 : 0.4)
                        .rotationEffect(.degrees(appeared ? 0 : -12))
                }
                VStack(spacing: 6) {
                    Text("NTHU Mate")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text(tr("清華校園生活，一個視窗搞定", "Your NTHU campus life in one window"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 12)

                VStack(spacing: 8) {
                    ProgressView(value: max(model.launchProgress, 0.04))
                        .progressViewStyle(.linear)
                        .tint(accent)
                        .frame(width: 240)
                        .animation(.easeOut(duration: 0.4), value: model.launchProgress)
                    Text(model.launchStep.isEmpty ? tr("啟動中…", "Starting…") : model.launchStep)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.opacity)
                        .animation(.easeInOut(duration: 0.25), value: model.launchStep)
                }
                .opacity(appeared ? 1 : 0)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.62)) { appeared = true }
            withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(tr("NTHU Mate 載入中", "NTHU Mate is loading"))
    }
}
