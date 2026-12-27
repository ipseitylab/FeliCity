import SwiftUI

/// Run the decoder on the concurrent executor in the caller's task. In
/// particular, archive pages and the model converter observe cancellation.
@concurrent
func prepareContent<Value: Sendable>(
    _ work: @Sendable () async throws -> Value
) async throws -> Value {
    try Task.checkCancellation()
    return try await work()
}

extension Studio {
    var loadingContent: Bool { contentTask != nil }

    /// Only read/prepare operations are cancellable. Writes and installations
    /// must finish their atomic commit before the UI becomes available.
    func loadContent<Value: Sendable>(
        _ message: String,
        work: @escaping @Sendable () async throws -> Value,
        apply: @escaping @MainActor (Value) throws -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        guard !busy, !saving else { toast("waitForIO"); return }
        stopMoving()
        let edit = editGeneration
        contentTask = Task(priority: .userInitiated) {
            let result: Result<Value, Error>
            do { result = .success(try await prepareContent(work)) }
            catch { result = .failure(error) }

            // Cancel releases the UI immediately. Even a non-cooperative
            // decoder finishing later must leave a newer request untouched.
            guard !Task.isCancelled else { return }
            contentTask = nil
            busy = false
            guard editGeneration == edit else { toast("loadChanged"); return }
            do { try apply(result.get()) }
            catch is CancellationError { return }
            catch { failed(error) }
        }
        busyMessage = message
        busy = true
    }

    func cancelContentLoad() {
        guard let request = contentTask else { return }
        request.cancel()
        contentTask = nil
        busy = false
    }
}

/// This is outside the disabled game controls so Cancel stays clickable
/// in the menu, the map editor and the live city.
struct ContentProgress: View {
    @ObservedObject var s: Studio

    var body: some View {
        ZStack {
            Color.black.opacity(0.23).ignoresSafeArea().accessibilityHidden(true)
            HStack(spacing: 14) {
                ProgressView().controlSize(.small).accessibilityHidden(true)
                Text(s.text(s.busyMessage)).font(.system(size: 15, weight: .medium))
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: s.cancelContentLoad) {
                    Label(s.text("cancel"), systemImage: "escape")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .keyboardShortcut(.cancelAction)
            }
            .padding(.leading, 22).padding(.trailing, 12).padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 24))
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .environment(\.layoutDirection, s.words.active(s.chinese).direction == .rtl ? .rightToLeft : .leftToRight)
    }
}
