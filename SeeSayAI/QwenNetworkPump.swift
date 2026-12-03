import Foundation

// SEESAY_PERFORMANCE_LOCAL_SELECTION_03
// SEESAY_RESUMABLE_STREAM_V04
// NSURLSession delegate delivers DATA CHUNKS off-main; no await per byte.
// Raw network chunks use unbounded stream to avoid silently losing SSE bytes.
private nonisolated final class SeeSayChunkDelegate: NSObject, URLSessionDataDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let continuation: AsyncThrowingStream<Data, Error>.Continuation
    private let credential: String
    private var responseCode: Int = 0
    private var requestID: String?
    private var errorBody = Data()
    private var responseError: Error?

    init(continuation: AsyncThrowingStream<Data, Error>.Continuation, credential: String) {
        self.continuation = continuation
        self.credential = credential
    }
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask,
                    didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse else {
            responseError = AIError.invalidResponse
            completionHandler(.cancel)
            return
        }
        responseCode = http.statusCode
        requestID = http.value(forHTTPHeaderField: "x-request-id") ?? http.value(forHTTPHeaderField: "x-dashscope-request-id")
        if (200..<300).contains(http.statusCode),
            http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/event-stream") != true {
            responseError = AIError.invalidResponse
            completionHandler(.cancel)
        } else {
            completionHandler(.allow)
        }
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !(200..<300).contains(responseCode) {
            if errorBody.count < 32768 { errorBody.append(data.prefix(32768-errorBody.count)) }
        } else {
            continuation.yield(data)
        }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let responseError { continuation.finish(throwing: responseError) }
        else if !(200..<300).contains(responseCode), responseCode != 0 {
            continuation.finish(throwing: QwenServiceError.make(status: responseCode, data: errorBody,
                                                                 key: credential, requestID: requestID))
        } else if let error { continuation.finish(throwing: error) }
        else if responseCode == 0 { continuation.finish(throwing: AIError.invalidResponse) }
        else { continuation.finish() }
    }
}

nonisolated enum QwenNetworkPump {
    nonisolated static func stream(configuration: URLSessionConfiguration, request: URLRequest, key: String)
        -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(2)) { continuation in
            let worker = Task.detached(priority: .userInitiated) {
                var answer = ""
                let (chunks, chunkContinuation) = AsyncThrowingStream<Data, Error>.makeStream(bufferingPolicy: .unbounded)
                let delegate = SeeSayChunkDelegate(continuation: chunkContinuation, credential: key)
                let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
                let requestTask = session.dataTask(with: request)
                defer { requestTask.cancel(); session.invalidateAndCancel() }
                do {
                    requestTask.resume()
                    var parser = QwenSSEParser()
                    var lines = SSELineDecoder()
                    var finished = false
                    var limited = false
                    var lastSent = 0.0
                    func accept(_ event: QwenStreamEvent?) throws {
                        guard let event else { return }
                        if event.failed { throw AIError.invalidResponse }
                        if !event.text.isEmpty {
                            answer.append(event.text)
                            guard answer.utf8.count <= 200_000 else {
                                throw AIError.context("回答超过本地显示限制，已停止接收。")
                            }
                            let now = ProcessInfo.processInfo.systemUptime
                            if now - lastSent >= 0.10 {
                                continuation.yield(answer)
                                lastSent = now
                            }
                        }
                        finished = finished || event.finished
                        limited = limited || event.limited
                    }
                    for try await chunk in chunks {
                        try Task.checkCancellation()
                        for byte in chunk {
                            if let line = try lines.consume(byte) { try accept(parser.consume(line)) }
                        }
                        if finished { break }
                    }
                    if !finished {
                        try accept(parser.consume(lines.flushLine()))
                        try accept(parser.flush())
                    }
                    try Task.checkCancellation()
                    guard finished else { throw AIError.interrupted }
                    guard !answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw AIError.invalidResponse }
                    if limited { answer += "\n\n（本次回答达到输出长度上限，可继续追问。）" }
                    continuation.yield(answer)
                    continuation.finish()
                } catch is CancellationError {
                    if !answer.isEmpty { continuation.yield(answer) }
                    continuation.finish(throwing: CancellationError())
                } catch let error as URLError where error.code == .cancelled {
                    if !answer.isEmpty { continuation.yield(answer) }
                    continuation.finish(throwing: CancellationError())
                } catch let error as URLError where error.code == .timedOut {
                    if !answer.isEmpty { continuation.yield(answer) }
                    continuation.finish(throwing: AIError.context("模型连接超时。已保存接收到的内容，可从快照继续生成。"))
                } catch let error as AIError {
                    if !answer.isEmpty { continuation.yield(answer) }
                    continuation.finish(throwing: error)
                } catch {
                    if !answer.isEmpty { continuation.yield(answer) }
                    continuation.finish(throwing: AIError.network)
                }
            }
            continuation.onTermination = { @Sendable _ in worker.cancel() }
        }
    }
}
