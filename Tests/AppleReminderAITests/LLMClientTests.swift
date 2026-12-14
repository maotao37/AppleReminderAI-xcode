//
//  LLMClientTests.swift
//  AppleReminderAI
//
//  Created by mao.tao
//  多协议接口客户端、地址校验与连通性测试单元测试
//

import Testing
import Foundation
@testable import AppleReminderAICore

/// 基于 URLProtocol 的网络桩，用于拦截并验证请求报文
private final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    nonisolated private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]

    /// 为指定测试标识注册独立的请求拦截处理器（避免并发测试相互干扰）
    nonisolated static func register(testID: String, handler: @escaping Handler) {
        lock.lock()
        handlers[testID] = handler
        lock.unlock()
    }

    nonisolated static func unregister(testID: String) {
        lock.lock()
        handlers.removeValue(forKey: testID)
        lock.unlock()
    }

    nonisolated private static func handler(for request: URLRequest) -> Handler? {
        guard let testID = request.value(forHTTPHeaderField: "X-Test-ID") else { return nil }
        lock.lock()
        let result = handlers[testID]
        lock.unlock()
        return result
    }

    nonisolated override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    nonisolated override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    nonisolated override func startLoading() {
        guard let handler = Self.handler(for: request) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    nonisolated override func stopLoading() {}
}

/// 读取 URLRequest 的请求体（兼容 httpBody 与 httpBodyStream）
private func bodyData(of request: URLRequest) -> Data? {
    if let body = request.httpBody {
        return body
    }
    guard let stream = request.httpBodyStream else { return nil }
    stream.open()
    defer { stream.close() }
    var data = Data()
    let bufferSize = 1024
    let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
    defer { buffer.deallocate() }
    while stream.hasBytesAvailable {
        let count = stream.read(buffer, maxLength: bufferSize)
        if count <= 0 { break }
        data.append(buffer, count: count)
    }
    return data
}

/// 构造隔离的测试客户端与请求桩会话
private func makeMockClient(
    handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
) -> (client: LLMClient, cleanup: () -> Void) {
    let testID = UUID().uuidString
    MockURLProtocol.register(testID: testID, handler: handler)

    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    config.httpAdditionalHeaders = ["X-Test-ID": testID]
    let session = URLSession(configuration: config)
    return (LLMClient(session: session), { MockURLProtocol.unregister(testID: testID) })
}

@Suite("多协议接口与地址校验")
struct LLMClientTests {

    // MARK: - HTTP / HTTPS 地址校验

    @Test func validatedURLAllowsHTTPAndHTTPS() {
        #expect(AppSettings.validatedURL(from: "https://api.openai.com/v1")?.scheme == "https")
        #expect(AppSettings.validatedURL(from: "http://localhost:11434/v1")?.scheme == "http")
        #expect(AppSettings.validatedURL(from: "http://192.168.1.50:8080/v1")?.host == "192.168.1.50")
        #expect(AppSettings.validatedURL(from: "http://gateway.internal/anthropic")?.scheme == "http")
    }

    @Test func validatedURLRejectsInvalidSchemesAndEmptyHosts() {
        #expect(AppSettings.validatedURL(from: "") == nil)
        #expect(AppSettings.validatedURL(from: "   ") == nil)
        #expect(AppSettings.validatedURL(from: "ftp://example.com/v1") == nil)
        #expect(AppSettings.validatedURL(from: "https://") == nil)
        #expect(AppSettings.validatedURL(from: "api.openai.com/v1") == nil)
    }

    // MARK: - 端点推导

    @Test func openAIEndpointResolution() throws {
        let v1 = try #require(URL(string: "https://api.openai.com/v1"))
        #expect(LLMClient.endpointURL(for: .openAI, baseURL: v1).absoluteString == "https://api.openai.com/v1/chat/completions")

        let trailingSlash = try #require(URL(string: "http://192.168.1.10:8000/v1/"))
        #expect(LLMClient.endpointURL(for: .openAI, baseURL: trailingSlash).absoluteString == "http://192.168.1.10:8000/v1/chat/completions")

        let full = try #require(URL(string: "https://api.openai.com/v1/chat/completions"))
        #expect(LLMClient.endpointURL(for: .openAI, baseURL: full).absoluteString == "https://api.openai.com/v1/chat/completions")
    }

    @Test func anthropicEndpointResolution() throws {
        let root = try #require(URL(string: "https://api.anthropic.com"))
        #expect(LLMClient.endpointURL(for: .anthropic, baseURL: root).absoluteString == "https://api.anthropic.com/v1/messages")

        let withV1 = try #require(URL(string: "https://api.anthropic.com/v1"))
        #expect(LLMClient.endpointURL(for: .anthropic, baseURL: withV1).absoluteString == "https://api.anthropic.com/v1/messages")

        let customPrefix = try #require(URL(string: "http://10.0.0.5:3000/anthropic"))
        #expect(LLMClient.endpointURL(for: .anthropic, baseURL: customPrefix).absoluteString == "http://10.0.0.5:3000/anthropic/v1/messages")

        let full = try #require(URL(string: "https://api.anthropic.com/v1/messages"))
        #expect(LLMClient.endpointURL(for: .anthropic, baseURL: full).absoluteString == "https://api.anthropic.com/v1/messages")
    }

    // MARK: - 请求构建

    @Test func buildRequestForOpenAIAndAnthropic() throws {
        let openAIConfig = LLMConfiguration(
            providerType: .openAI,
            apiKey: "sk-test-1",
            baseURL: "http://192.168.1.8:8080/v1",
            model: "demo-model-a"
        )
        let openAIReq = try LLMClient.buildRequest(
            configuration: openAIConfig,
            systemPrompt: "sys",
            userPrompt: "usr",
            expectJSONObject: true
        )
        #expect(openAIReq.url?.absoluteString == "http://192.168.1.8:8080/v1/chat/completions")
        #expect(openAIReq.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test-1")
        let openAIBodyData = try #require(openAIReq.httpBody)
        let openAIBody = try #require(
            try JSONSerialization.jsonObject(with: openAIBodyData) as? [String: Any]
        )
        #expect(openAIBody["response_format"] != nil)
        #expect((openAIBody["messages"] as? [[String: String]])?.count == 2)

        let anthropicConfig = LLMConfiguration(
            providerType: .anthropic,
            apiKey: "sk-ant-test-2",
            baseURL: "https://api.anthropic.com",
            model: "demo-model-b"
        )
        let anthropicReq = try LLMClient.buildRequest(
            configuration: anthropicConfig,
            systemPrompt: "sys",
            userPrompt: "usr",
            expectJSONObject: false
        )
        #expect(anthropicReq.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(anthropicReq.value(forHTTPHeaderField: "x-api-key") == "sk-ant-test-2")
        #expect(anthropicReq.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(anthropicReq.value(forHTTPHeaderField: "Authorization") == nil)
        let anthropicBodyData = try #require(anthropicReq.httpBody)
        let anthropicBody = try #require(
            try JSONSerialization.jsonObject(with: anthropicBodyData) as? [String: Any]
        )
        #expect(anthropicBody["system"] as? String == "sys")
        #expect(anthropicBody["max_tokens"] as? Int == 8192)
        #expect(anthropicBody["response_format"] == nil)
        #expect((anthropicBody["messages"] as? [[String: String]])?.count == 1)
    }

    // MARK: - 响应提取与 JSON 解析

    @Test func extractTextAndMarkdownJSON() throws {
        let anthropicJSON: [String: Any] = [
            "content": [
                ["type": "thinking", "thinking": "internal"],
                ["type": "text", "text": "```json\n{\"items\": [{\"title\": \"交周报\"}]}\n```"]
            ]
        ]
        let anthropicData = try JSONSerialization.data(withJSONObject: anthropicJSON)
        let text = try LLMClient.extractTextContent(from: anthropicData, providerType: .anthropic)
        let parsed = try LLMClient.extractJSONObject(from: text)
        let items = try #require(parsed["items"] as? [[String: Any]])
        #expect(items.first?["title"] as? String == "交周报")
    }

    // MARK: - 连通性测试与解析集成（网络桩）

    @Test func testConnectionOpenAIHTTP() async throws {
        let (client, cleanup) = makeMockClient { request in
            #expect(request.url?.absoluteString == "http://192.168.1.99:11434/v1/chat/completions")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer test-key")
            let payload: [String: Any] = [
                "choices": [
                    ["message": ["content": "OK"]]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .openAI,
            apiKey: "test-key",
            baseURL: "http://192.168.1.99:11434/v1",
            model: "local-model"
        )
        let result = try await client.testConnection(configuration: config)
        #expect(result.latencyMs >= 1)
        #expect(result.replyPreview == "OK")
    }

    @Test func testConnectionAnthropicHTTPS() async throws {
        let (client, cleanup) = makeMockClient { request in
            #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "ant-key")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
            let body = try JSONSerialization.jsonObject(with: bodyData(of: request) ?? Data()) as? [String: Any]
            #expect(body?["max_tokens"] as? Int == 1024)

            let payload: [String: Any] = [
                "content": [
                    ["type": "text", "text": "OK"]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .anthropic,
            apiKey: "ant-key",
            baseURL: "https://api.anthropic.com",
            model: "remote-model"
        )
        let result = try await client.testConnection(configuration: config)
        #expect(result.latencyMs >= 1)
        #expect(result.replyPreview == "OK")
    }

    @Test func testConnectionMapsUnauthorizedError() async {
        let (client, cleanup) = makeMockClient { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data())
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .anthropic,
            apiKey: "bad-key",
            baseURL: "https://api.anthropic.com",
            model: "remote-model"
        )

        do {
            _ = try await client.testConnection(configuration: config)
            Issue.record("预期 401 响应应抛出 invalidAPIKey 错误")
        } catch let error as ParserError {
            if case .invalidAPIKey = error {
                // 符合预期
            } else {
                Issue.record("预期 invalidAPIKey，实际为: \(error)")
            }
        } catch {
            Issue.record("预期 ParserError，实际为: \(error)")
        }
    }

    @Test func parserSupportsAnthropicMarkdownJSONResponse() async throws {
        let (client, cleanup) = makeMockClient { request in
            #expect(request.url?.absoluteString == "http://127.0.0.1:8080/v1/messages")
            let jsonContent = """
            ```json
            {
              "items": [
                {
                  "type": "reminder",
                  "title": "提交周报",
                  "dueDate": "2026-12-15",
                  "datePrecision": "date",
                  "isAllDay": true,
                  "confidence": 0.95
                }
              ]
            }
            ```
            """
            let payload: [String: Any] = [
                "content": [
                    ["type": "text", "text": jsonContent]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .anthropic,
            apiKey: "ant-key",
            baseURL: "http://127.0.0.1:8080",
            model: "remote-model"
        )
        let parser = OpenAIParser(client: client, configuration: config)
        let items = try await parser.parse("明天提交周报")
        #expect(items.count == 1)
        #expect(items[0].title == "提交周报")
        #expect(items[0].type == .reminder)
        #expect(items[0].isAllDay)
    }

    @Test func testConnectionAnthropicThinkingOnlyFallback() async throws {
        let (client, cleanup) = makeMockClient { request in
            let payload: [String: Any] = [
                "id": "msg_test_thinking_only",
                "type": "message",
                "role": "assistant",
                "content": [
                    [
                        "type": "thinking",
                        "thinking": "The user has sent a message asking me to reply with \"OK\".",
                        "signature": "sig-demo"
                    ]
                ],
                "stop_reason": "max_tokens"
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .anthropic,
            apiKey: "ant-key",
            baseURL: "https://api.anthropic.com",
            model: "remote-model"
        )
        let result = try await client.testConnection(configuration: config)
        #expect(result.replyPreview.contains("The user has sent a message"))
    }

    @Test func sendChatRequestRejectsThinkingOnlyMaxTokensTruncation() async throws {
        let payload: [String: Any] = [
            "content": [
                ["type": "thinking", "thinking": "incomplete thought"]
            ],
            "stop_reason": "max_tokens"
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)

        #expect {
            try LLMClient.extractTextContent(from: data, providerType: .anthropic)
        } throws: { error in
            guard let parserError = error as? ParserError,
                  case .parseFailure(let message) = parserError else {
                return false
            }
            return message == L10n.Errors.responseTruncated
        }
    }

    @Test func testConnectionOpenAIReasoningFallback() async throws {
        let (client, cleanup) = makeMockClient { request in
            let payload: [String: Any] = [
                "choices": [
                    [
                        "message": [
                            "content": "",
                            "reasoning_content": "准备回复 OK"
                        ],
                        "finish_reason": "length"
                    ]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: payload)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, data)
        }
        defer { cleanup() }

        let config = LLMConfiguration(
            providerType: .openAI,
            apiKey: "test-key",
            baseURL: "https://api.example.com/v1",
            model: "demo-model"
        )
        let result = try await client.testConnection(configuration: config)
        #expect(result.replyPreview == "准备回复 OK")
    }
}
