import SwiftUI

@main
struct RideArchitectApp: App {
    @StateObject private var bleManager = TrainerBLEManager()
    @StateObject private var courseStore = CourseLibraryStore()
    @StateObject private var questionBank = QuestionBankStore()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(bleManager)
                .environmentObject(courseStore)
                .environmentObject(questionBank)
        }
    }
}
