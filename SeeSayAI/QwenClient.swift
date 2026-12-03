import Foundation

// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
// SEESAY_RESUMABLE_STREAM_V04
// Only UI coalesced snapshots return to MainActor; all networking and SSE parsing off-main.
@MainActor enum QwenClient {
    static func stream(config: AIConfiguration, key: String, history: [AIMessage], content: [AIContentPart],
                       test: Bool = false, purpose: AIRequestPurpose = .answer,
                       sessionConfiguration: URLSessionConfiguration? = nil, onUpdate: (String) -> Void) async throws -> String {
        try Task.checkCancellation()
        let request = try QwenRequestBuilder.make(config: config, key: key, history: history,
                                                  content: content, test: test, purpose: purpose)
        let configuration = sessionConfiguration ?? URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = purpose == .voiceCleanup ? 15 : 120
        configuration.timeoutIntervalForResource = purpose == .voiceCleanup ? 25 : 600
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        var answer = ""
        for try await snapshot in QwenNetworkPump.stream(configuration: configuration, request: request, key: key) {
            try Task.checkCancellation()
            answer = snapshot
            onUpdate(answer)
        }
        try Task.checkCancellation()
        return answer
    }
}
