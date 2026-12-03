import SwiftUI
import Cocoa

/// The settings window: every extra can be switched on or off here. Changes apply at once.
struct SettingsView: View {
    @AppStorage(PrefKey.onlyWhenRunning) private var onlyWhenRunning = true
    @AppStorage(PrefKey.hideWhenIdle) private var hideWhenIdle = false
    @AppStorage(PrefKey.peekOnChange) private var peekOnChange = true
    @AppStorage(PrefKey.openOnHover) private var openOnHover = true
    @AppStorage(PrefKey.hoverDelay) private var hoverDelay = 0.3
    @AppStorage(PrefKey.gestures) private var gestures = true
    @AppStorage(PrefKey.haptics) private var haptics = true

    @AppStorage(PrefKey.permissionButtons) private var permissionButtons = true
    @AppStorage(PrefKey.permissionWait) private var permissionWait = 60
    @AppStorage(PrefKey.errorState) private var errorState = true
    @AppStorage(PrefKey.outOfTokensState) private var outOfTokensState = true
    @AppStorage(PrefKey.sweat) private var sweat = true
    @AppStorage(PrefKey.subagents) private var subagents = true
    @AppStorage(PrefKey.taskProgress) private var taskProgress = true
    @AppStorage(PrefKey.usageRings) private var usageRings = true
    @AppStorage(PrefKey.compactRing) private var compactRing = false
    @AppStorage(PrefKey.hideMenuBarIcon) private var hideMenuBarIcon = false
    @AppStorage(PrefKey.followChats) private var followChats = true
    @State private var hasAccess = ChatWatcher.hasAccess
    private let accessCheck = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section("When to show") {
                Toggle("Only while Claude is open", isOn: $onlyWhenRunning)
                Toggle("Show while Claude is Ready", isOn: Binding(get: { !hideWhenIdle }, set: { hideWhenIdle = !$0 }))
                Toggle("Pop open when Claude needs you, is done, hits an error or runs out", isOn: $peekOnChange)
            }

            Section {
                Toggle("Follow regular Claude chats", isOn: $followChats)
                    .onChange(of: followChats) { _, on in if on && !hasAccess { ChatWatcher.requestAccess() } }
                if followChats && !hasAccess {
                    HStack {
                        Label("Needs Accessibility access", systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Spacer()
                        Button("Give access…") {
                            ChatWatcher.requestAccess()
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            } header: {
                Text("Claude chats")
            } footer: {
                Text("Shows Building while Claude writes an answer in the Claude app, and Done when it's finished. Notch Claude only looks for the Stop button and the window title. It never reads your messages.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .onReceive(accessCheck) { _ in hasAccess = ChatWatcher.hasAccess }

            Section {
                Toggle("Allow and Deny buttons in the notch", isOn: $permissionButtons)
                Picker("Wait for an answer in the notch", selection: $permissionWait) {
                    Text("30 seconds").tag(30)
                    Text("1 minute").tag(60)
                    Text("2 minutes").tag(120)
                    Text("5 minutes").tag(290)
                }
                .disabled(!permissionButtons)
            } header: {
                Text("Permission questions")
            } footer: {
                Text("After this time, or when you click Answer in Terminal, Claude asks in the terminal as usual.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("States") {
                Toggle("Error state when Claude stops with an error", isOn: $errorState)
                Toggle("Sleeping with a countdown when you're out of tokens", isOn: $outOfTokensState)
                Toggle("Sweat when context or usage runs low", isOn: $sweat)
            }

            Section("Extras") {
                Toggle("Helper mascots for subagents", isOn: $subagents)
                Toggle("Task progress (3/7) instead of time", isOn: $taskProgress)
                Toggle("Usage rings in the open notch", isOn: $usageRings)
                Toggle("Small usage ring in the closed notch", isOn: $compactRing)
            }

            Section {
                Toggle("Hide the menu bar icon", isOn: $hideMenuBarIcon)
            } header: {
                Text("Menu bar")
            } footer: {
                Text("To get back here, use the gear in the open notch, or open Notch Claude again from Applications or Spotlight.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section("Feel") {
                Toggle("Open on hover", isOn: $openOnHover)
                Picker("Hover delay", selection: $hoverDelay) {
                    Text("Quick (0.15 s)").tag(0.15)
                    Text("Normal (0.3 s)").tag(0.3)
                    Text("Relaxed (0.6 s)").tag(0.6)
                }
                .disabled(!openOnHover)
                Toggle("Swipe down to open, up to close", isOn: $gestures)
                Toggle("Haptic feedback", isOn: $haptics)
            }

            Section {
                HStack {
                    Text("Notch Claude by Parkbench People")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Link("GitHub", destination: MenuBar.authorURL)
                }
                .font(.footnote)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .frame(minHeight: 560)
    }
}

/// Opens (or brings back) the settings window.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Notch Claude Settings"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
