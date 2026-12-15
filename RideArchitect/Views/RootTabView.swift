import SwiftUI

struct RootTabView: View {
    @EnvironmentObject var ble: TrainerBLEManager
    @EnvironmentObject var questionBank: QuestionBankStore

    @State private var selectedTab: Int = 0
    @State private var activeQuizSession: QuizRunSession? = nil

    var body: some View {
        TabView(selection: $selectedTab) {
            RideStudyView(
                activeQuizSession: $activeQuizSession,
                selectedTab: $selectedTab
            )
            .tabItem {
                Label("骑行学习", systemImage: "bicycle")
            }
            .tag(0)

            CoursesView(
                selectedTab: $selectedTab,
                activeQuizSession: $activeQuizSession
            )
            .tabItem {
                Label("视频切片", systemImage: "scissors")
            }
            .tag(1)

            QuestionBankView(
                selectedTab: $selectedTab,
                activeQuizSession: $activeQuizSession
            )
            .tabItem {
                Label("架构题库", systemImage: "books.vertical.fill")
            }
            .tag(2)

            NavigationStack {
                DeviceSettingsView(isSheetMode: false)
            }
            .tabItem {
                Label("设备设置", systemImage: "antenna.radiowaves.left.and.right")
            }
            .tag(3)
        }
        .tint(CockpitTheme.accentCyan)
        .preferredColorScheme(.dark)
        .task {
            if ble.settings.useRemoteQuestionBank {
                await questionBank.testAndRefreshRemote(
                    baseURL: ble.settings.shanganzhiServerURL,
                    useRemote: true
                )
            }
        }
    }
}
