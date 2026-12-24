import NoteUpload
import SwiftUI

/// The whole app: the front camera, his questions near the lens, and a record button.
struct FilmView: View {
    @StateObject private var sender = VideoSender.shared
    @Environment(\.scenePhase) private var phase
    @State private var recorder = CameraRecorder()
    @State private var ready = false
    @State private var recording = false
    @State private var problem: String?
    @State private var showingLinks = false
    /// Kept between launches, so the last questions still show with no signal.
    @AppStorage("questions") private var saved = Data()

    private var questions: [String] { (try? QuestionList.parse(saved))?.questions ?? [] }

    var body: some View {
        ZStack {
            CameraPreview(recorder: recorder).ignoresSafeArea()
            VStack(spacing: 12) {
                cards
                Spacer()
                ForEach([problem, sender.status, sendingLine].compactMap { $0 }, id: \.self) { text in
                    Text(text)
                        .font(.callout)
                        .padding(8)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                }
                controls
            }
            .padding()
        }
        .foregroundStyle(.white)
        .background(.black)
        .sheet(isPresented: $showingLinks, onDismiss: refresh) { LinksView() }
        .task {
            showingLinks = BucketLink.upload.value.isEmpty
            do {
                try await recorder.configure()
                recorder.startRunning()
                ready = true
            } catch {
                problem = error.localizedDescription
            }
        }
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { refresh() }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }

    /// Swipe for the next question.
    @ViewBuilder
    private var cards: some View {
        if questions.isEmpty {
            Text("No questions waiting. Say what's on your mind.")
                .font(.title3)
                .padding()
                .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        } else {
            TabView {
                ForEach(Array(questions.enumerated()), id: \.offset) { index, question in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Question \(index + 1) of \(questions.count)").font(.caption).opacity(0.8)
                            Text(question).font(.system(size: 26, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .padding(.bottom, 32) // clear of the page dots
                    }
                }
            }
            .tabViewStyle(.page)
            .frame(height: 260)
            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var sendingLine: String? {
        sender.sending.isEmpty ? nil : "Sending (\(sender.sending.count)). You can leave the app."
    }

    private var controls: some View {
        ZStack {
            Button {
                Task { await toggle() }
            } label: {
                RoundedRectangle(cornerRadius: recording ? 6 : 32)
                    .fill(.red)
                    .frame(width: recording ? 36 : 64, height: recording ? 36 : 64)
                    .frame(width: 80, height: 80)
                    .overlay(Circle().stroke(.white, lineWidth: 4))
            }
            .disabled(!ready)
            .opacity(ready ? 1 : 0.4)
            .accessibilityLabel(recording ? "Stop and send" : "Record")

            HStack {
                Spacer()
                Button { showingLinks = true } label: {
                    Image(systemName: "gear")
                        .font(.title2)
                        .frame(width: 56, height: 56)
                        .background(.black.opacity(0.5), in: Circle())
                }
                .disabled(recording)
                .accessibilityLabel("Links")
            }
        }
    }

    private func toggle() async {
        if recording {
            // An error here means a call or a switch away already ended the take. What was filmed
            // is in the outbox either way, so it is sent all the same.
            do { _ = try await recorder.stopRecording() } catch {
                problem = "Filming had already stopped, so the end may be missing."
            }
            recording = false
            sender.finishedFilming()
        } else {
            problem = nil
            recorder.startRecording(to: sender.newVideo())
            recording = true
        }
    }

    /// On opening, and after the links change: send anything waiting and fetch the questions.
    private func refresh() {
        guard !recording else { return }
        sender.sendWaiting()
        Task { await loadQuestions() }
    }

    private func loadQuestions() async {
        guard !BucketLink.questions.value.isEmpty else { return }
        do {
            var request = URLRequest(url: try QuestionList.link(BucketLink.questions.value))
            request.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, _) = try await URLSession.shared.data(for: request)
            _ = try QuestionList.parse(data) // only a real list replaces the saved one
            saved = data
        } catch {
            problem = "Couldn't fetch new questions, so these may be old. \(error.localizedDescription)"
        }
    }
}
