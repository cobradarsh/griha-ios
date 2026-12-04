import SwiftUI
import LocalAuthentication

@main
struct GrihaApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    init() { Theme.applyAppearance() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
                .onOpenURL { store.open($0) }
        }
        .onChange(of: phase) { p in
            if p == .background && store.data.settings.faceID && !store.demo { store.locked = true }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        ZStack {
            TabView(selection: $store.tab) {
                BuildingView()
                    .tabItem { Label("Building", systemImage: "building.2.fill") }
                    .tag(Tab.building)
                BillsView()
                    .tabItem { Label("Bills", systemImage: "doc.text.viewfinder") }
                    .tag(Tab.bills)
                NotesView()
                    .tabItem { Label("Notes", systemImage: "note.text") }
                    .tag(Tab.notes)
                SetupView()
                    .tabItem { Label("Setup", systemImage: "slider.horizontal.3") }
                    .tag(Tab.setup)
            }
            .tint(Theme.gold)

            if let t = store.toast {
                VStack {
                    Spacer()
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        Text(t).foregroundStyle(Theme.text)
                    }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 18).padding(.vertical, 12)
                    .background(Capsule().fill(Theme.raised))
                    .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
                    .padding(.bottom, 96)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .allowsHitTesting(false)
            }

            if store.locked { LockView() }
        }
        .animation(.easeOut(duration: 0.2), value: store.toast)
        .fullScreenCover(item: $store.scan) { req in
            ScanFlowView(request: req).environmentObject(store)
        }
        .alert("Griha", isPresented: Binding(get: { store.problem != nil }, set: { if !$0 { store.problem = nil } })) {
            Button("OK") { store.problem = nil }
        } message: { Text(store.problem ?? "") }
        .onAppear {
            store.applyLaunchEnvironment()
            Diag.startIfAsked(store)
        }
    }
}

struct LockView: View {
    @EnvironmentObject var store: Store
    @State private var trying = false

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Glyph(symbol: "lock.fill", size: 86)
            Text("Griha is locked").font(Theme.num(24, .bold)).foregroundStyle(Theme.text)
            Spacer()
            GoldButton(title: "Unlock", symbol: "faceid") { unlock() }
                .padding(.horizontal, 40)
                .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg.ignoresSafeArea())
        .onAppear { unlock() }
    }

    private func unlock() {
        guard !trying else { return }
        trying = true
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            // No Face ID or passcode set on the phone: nothing to check against.
            trying = false
            store.locked = false
            return
        }
        ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your rent records") { ok, _ in
            DispatchQueue.main.async {
                trying = false
                if ok { store.locked = false }
            }
        }
    }
}
