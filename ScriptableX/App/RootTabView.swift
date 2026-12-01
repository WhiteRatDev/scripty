import ScriptableXCore
import SwiftUI
import UIKit

struct RootTabView: View {
    @EnvironmentObject private var app: AppModel
    @EnvironmentObject private var settings: SettingsStore

    init() {
        AppearanceSetup.apply()
    }

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $app.selectedTab) {
                ScriptsView()
                    .tabItem {
                        Label(AppTab.scripts.title, systemImage: AppTab.scripts.symbol)
                    }
                    .tag(AppTab.scripts)

                EditorView()
                    .tabItem {
                        Label(AppTab.editor.title, systemImage: AppTab.editor.symbol)
                    }
                    .tag(AppTab.editor)

                WidgetsView()
                    .tabItem {
                        Label(AppTab.widgets.title, systemImage: AppTab.widgets.symbol)
                    }
                    .tag(AppTab.widgets)

                ConsoleView()
                    .tabItem {
                        Label(AppTab.console.title, systemImage: AppTab.console.symbol)
                    }
                    .tag(AppTab.console)

                SettingsView()
                    .tabItem {
                        Label(AppTab.settings.title, systemImage: AppTab.settings.symbol)
                    }
                    .tag(AppTab.settings)
            }
            .tint(SXTheme.accent)

            if let toast = app.toast {
                SXToast(message: toast.message, isError: toast.isError)
                    .padding(.top, 6)
                    .transition(
                        .move(edge: .top)
                            .combined(with: .opacity)
                    )
                    .zIndex(2)
            }
        }
        .preferredColorScheme(settings.preferredColorScheme)
        .animation(.spring(response: 0.35, dampingFraction: 0.82), value: app.toast?.id)
        .alert(
            app.pendingAction?.title ?? "",
            isPresented: Binding(
                get: { app.pendingAction != nil },
                set: { presented in
                    if !presented {
                        app.cancelPendingAction()
                    }
                }
            ),
            presenting: app.pendingAction
        ) { action in
            Button(action.kind == .run ? "Run" : "Continue") {
                app.confirmPendingAction()
            }
            Button("Cancel", role: .cancel) {
                app.cancelPendingAction()
            }
        } message: { action in
            Text(action.message)
        }
    }
}

enum AppearanceSetup {
    private static var didApply = false

    static func apply() {
        guard !didApply else { return }
        didApply = true

        let tab = UITabBarAppearance()
        tab.configureWithOpaqueBackground()
        tab.backgroundColor = UIColor.sx(light: 0xFFFFFF, dark: 0x0D0F14)
        tab.shadowColor = UIColor.sx(light: 0xE4E6EC, dark: 0x262A33)
        let item = UITabBarItemAppearance()
        item.normal.iconColor = UIColor.sx(light: 0x8A90A0, dark: 0x666D7C)
        item.normal.titleTextAttributes = [
            .foregroundColor: UIColor.sx(light: 0x8A90A0, dark: 0x666D7C),
        ]
        item.selected.iconColor = UIColor(hex: 0x8B7CFF)
        item.selected.titleTextAttributes = [
            .foregroundColor: UIColor(hex: 0x8B7CFF),
        ]
        tab.stackedLayoutAppearance = item
        tab.inlineLayoutAppearance = item
        tab.compactInlineLayoutAppearance = item
        UITabBar.appearance().standardAppearance = tab
        UITabBar.appearance().scrollEdgeAppearance = tab

        let navigation = UINavigationBarAppearance()
        navigation.configureWithOpaqueBackground()
        navigation.backgroundColor = UIColor.sx(light: 0xF6F7FB, dark: 0x0D0F14)
        navigation.shadowColor = UIColor.sx(light: 0xE4E6EC, dark: 0x262A33)
        navigation.titleTextAttributes = [
            .foregroundColor: UIColor.sx(light: 0x12141A, dark: 0xFFFFFF),
        ]
        navigation.largeTitleTextAttributes = [
            .foregroundColor: UIColor.sx(light: 0x12141A, dark: 0xFFFFFF),
        ]
        UINavigationBar.appearance().standardAppearance = navigation
        UINavigationBar.appearance().compactAppearance = navigation
        UINavigationBar.appearance().scrollEdgeAppearance = navigation

        UITableView.appearance().backgroundColor = .clear
    }
}
