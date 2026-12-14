//
//  LLMClient.swift
//  AppleReminderAI
//
//  Created by mao.tao
//  多协议接口调用客户端：支持请求构建、响应提取、协议适配与连通性测试
//

import Foundation

/// 连通性测试结果
struct LLMConnectionTestResult: Equatable {
    /// 往返耗时（毫秒）
    let latencyMs: Int
    /// 服务端返回的简短文本预览
    let replyPreview: String
}

/// 多协议接口调用客户端
/// 统一封装不同兼容协议的请求格式、鉴权头、响应提取及错误映射
final class LLMClient {
    static let shared = LLMClient()

    private let session: URLSession

    /// 兼容接口版本请求头常量
    private static let anthropicAPIVersion = "2023-06-01"

    /// 解析任务的默认最大输出令牌数（预留推理过程与多条结构化输出空间）
    private static let defaultMaxTokens = 8192

    /// 连通性测试的最大输出令牌数（预留推理过程与正文输出空间）
    private static let testMaxTokens = 1024

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - 端点构建

    /// 根据协议类型与基础地址推导完整请求端点
    /// - Parameters:
    ///   - providerType: 接口协议类型
    ///   - baseURL: 已通过校验的 HTTP 或 HTTPS 基础地址
    /// - Returns: 拼接端点路径后的完整请求地址
    static func endpointURL(for providerType: LLMProviderType, baseURL: URL) -> URL {
        var trimmedPath = baseURL.path
        while trimmedPath.hasSuffix("/") {
            trimmedPath.removeLast()
        }
        let lowerPath = trimmedPath.lowercased()

        switch providerType {
        case .openAI:
            if lowerPath.hasSuffix("/chat/completions") {
                return baseURL
            }
            return baseURL
                .appendingPathComponent("chat")
                .appendingPathComponent("completions")

        case .anthropic:
            if lowerPath.hasSuffix("/messages") {
                return baseURL
            }
            if lowerPath.hasSuffix("/v1") {
                return baseURL.appendingPathComponent("messages")
            }
            return baseURL
                .appendingPathComponent("v1")
                .appendingPathComponent("messages")
        }
    }

    // MARK: - 请求构建

    /// 按指定配置和协议构建 HTTP/HTTPS 请求
    static func buildRequest(
        configuration: LLMConfiguration,
        systemPrompt: String?,
        userPrompt: String,
        expectJSONObject: Bool,
        temperature: Double? = 0.1,
        maxTokens: Int? = nil,
        timeoutInterval: TimeInterval = 30
    ) throws -> URLRequest {
        let apiKey = configuration.trimmedAPIKey
        guard !apiKey.isEmpty else {
            throw ParserError.invalidAPIKey
        }

        guard let baseURL = configuration.validatedBaseURL else {
            throw ParserError.parseFailure(L10n.Errors.invalidBaseURL)
        }

        let model = configuration.trimmedModel
        guard !model.isEmpty else {
            throw ParserError.parseFailure(L10n.Errors.missingModel)
        }

        let url = endpointURL(for: configuration.providerType, baseURL: baseURL)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeoutInterval
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")

        var body: [String: Any] = ["model": model]

        switch configuration.providerType {
        case .openAI:
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

            var messages: [[String: String]] = []
            if let systemPrompt, !systemPrompt.isEmpty {
                messages.append(["role": "system", "content": systemPrompt])
            }
            messages.append(["role": "user", "content": userPrompt])
            body["messages"] = messages

            if let temperature {
                body["temperature"] = temperature
            }
            if let maxTokens {
                body["max_tokens"] = maxTokens
            }
            if expectJSONObject {
                body["response_format"] = ["type": "json_object"]
            }

        case .anthropic:
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue(anthropicAPIVersion, forHTTPHeaderField: "anthropic-version")

            body["max_tokens"] = maxTokens ?? defaultMaxTokens
            body["messages"] = [["role": "user", "content": userPrompt]]

            if let systemPrompt, !systemPrompt.isEmpty {
                body["system"] = systemPrompt
            }
            if let temperature {
                body["temperature"] = temperature
            }
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    // MARK: - 网络发送与调用测试

    /// 发送单次对话请求并返回提取后的文本内容
    func sendChatRequest(
        configuration: LLMConfiguration,
        systemPrompt: String?,
        userPrompt: String,
        expectJSONObject: Bool,
        temperature: Double? = 0.1,
        maxTokens: Int? = nil,
        timeoutInterval: TimeInterval = 30,
        allowReasoningFallback: Bool = false
    ) async throws -> String {
        let request = try Self.buildRequest(
            configuration: configuration,
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            expectJSONObject: expectJSONObject,
            temperature: temperature,
            maxTokens: maxTokens,
            timeoutInterval: timeoutInterval
        )
        let data = try await performRequest(request)
        return try Self.extractTextContent(
            from: data,
            providerType: configuration.providerType,
            allowReasoningFallback: allowReasoningFallback
        )
    }

    /// 执行一次轻量级连通性测试（不做自动重试，超时时间更短）
    func testConnection(configuration: LLMConfiguration) async throws -> LLMConnectionTestResult {
        let start = ContinuousClock.now
        let maxTokens = configuration.providerType == .anthropic ? Self.testMaxTokens : nil

        let reply = try await sendChatRequest(
            configuration: configuration,
            systemPrompt: nil,
            userPrompt: "Reply with OK",
            expectJSONObject: false,
            temperature: nil,
            maxTokens: maxTokens,
            timeoutInterval: 20,
            allowReasoningFallback: true
        )

        let elapsed = ContinuousClock.now - start
        let milliseconds = max(
            1,
            Int(elapsed.components.seconds) * 1000
                + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
        )
        let trimmedReply = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        let preview = trimmedReply.count > 60 ? String(trimmedReply.prefix(60)) + "..." : trimmedReply
        return LLMConnectionTestResult(latencyMs: milliseconds, replyPreview: preview)
    }

    /// 执行底层 HTTP/HTTPS 请求并处理状态码映射
    private func performRequest(_ request: URLRequest) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError {
            if error.code == .cancelled {
                throw CancellationError()
            }
            throw ParserError.networkError(error)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw ParserError.parseFailure(L10n.Errors.invalidResponse)
        }

        switch httpResponse.statusCode {
        case 200:
            return data
        case 401:
            throw ParserError.invalidAPIKey
        case 429, 529:
            throw ParserError.rateLimitExceeded
        default:
            let detail = Self.extractErrorMessage(from: data)
            throw ParserError.parseFailure(L10n.Errors.apiError(httpResponse.statusCode, detail))
        }
    }

    // MARK: - 响应解析

    /// 从不同协议的 JSON 响应中提取文本正文
    /// - Parameters:
    ///   - data: 服务端返回的原始响应数据
    ///   - providerType: 接口协议类型
    ///   - allowReasoningFallback: 当正文为空时是否允许回退提取推理过程文本（仅用于连通性测试）
    static func extractTextContent(
        from data: Data,
        providerType: LLMProviderType,
        allowReasoningFallback: Bool = false
    ) throws -> String {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParserError.parseFailure(L10n.Errors.cannotParseResponse)
        }

        switch providerType {
        case .openAI:
            guard let choices = json["choices"] as? [[String: Any]],
                  let firstChoice = choices.first,
                  let message = firstChoice["message"] as? [String: Any] else {
                throw ParserError.parseFailure(L10n.Errors.cannotParseResponse)
            }

            if let content = message["content"] as? String {
                let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }

            // 兼容部分服务端将正文拆分为内容片段数组的情况
            if let parts = message["content"] as? [[String: Any]] {
                let texts = parts.compactMap { part -> String? in
                    if let type = part["type"] as? String, type != "text" {
                        return nil
                    }
                    return part["text"] as? String
                }
                let joined = texts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                if !joined.isEmpty {
                    return joined
                }
            }

            // 连通性测试场景下，若服务端先返回了推理内容且未输出正文，回退读取推理文本以确认链路可用
            if allowReasoningFallback {
                for key in ["reasoning_content", "reasoning"] {
                    if let reasoning = (message[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !reasoning.isEmpty {
                        return reasoning
                    }
                }
            }

            if (firstChoice["finish_reason"] as? String) == "length" {
                throw ParserError.parseFailure(L10n.Errors.responseTruncated)
            }
            throw ParserError.parseFailure(L10n.Errors.cannotParseResponse)

        case .anthropic:
            guard let blocks = json["content"] as? [[String: Any]] else {
                throw ParserError.parseFailure(L10n.Errors.cannotParseResponse)
            }

            // 跳过非正文块（如推理过程块），优先汇总文本块内容
            let texts = blocks.compactMap { block -> String? in
                if let type = block["type"] as? String, type != "text" {
                    return nil
                }
                return block["text"] as? String
            }
            let joined = texts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                return joined
            }

            // 连通性测试场景下，若输出在推理阶段被截断而尚未产生正文块，回退读取推理片段以确认连通
            if allowReasoningFallback {
                let thinkingTexts = blocks.compactMap { block -> String? in
                    guard (block["type"] as? String) == "thinking" else { return nil }
                    return block["thinking"] as? String
                }
                let thinkingJoined = thinkingTexts.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if !thinkingJoined.isEmpty {
                    return thinkingJoined
                }
            }

            if (json["stop_reason"] as? String) == "max_tokens" {
                throw ParserError.parseFailure(L10n.Errors.responseTruncated)
            }
            throw ParserError.parseFailure(L10n.Errors.cannotParseResponse)
        }
    }

    /// 从返回文本中提取 JSON 对象字典（自动剥离 Markdown 代码块或前后说明文字）
    static func extractJSONObject(from text: String) throws -> [String: Any] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let directData = trimmed.data(using: .utf8),
           let directObject = try? JSONSerialization.jsonObject(with: directData) as? [String: Any] {
            return directObject
        }

        // 剥离可能包裹在外部的 ```json ... ``` 围栏
        let stripped = stripMarkdownCodeFence(from: trimmed)
        if let strippedData = stripped.data(using: .utf8),
           let strippedObject = try? JSONSerialization.jsonObject(with: strippedData) as? [String: Any] {
            return strippedObject
        }

        // 兜底截取最外层花括号内的 JSON 片段
        if let startIndex = stripped.firstIndex(of: "{"),
           let endIndex = stripped.lastIndex(of: "}"),
           startIndex < endIndex {
            let candidate = String(stripped[startIndex...endIndex])
            if let candidateData = candidate.data(using: .utf8),
               let candidateObject = try? JSONSerialization.jsonObject(with: candidateData) as? [String: Any] {
                return candidateObject
            }
        }

        throw ParserError.parseFailure(L10n.Errors.cannotParseJSON)
    }

    /// 提取服务端返回的错误详情，优先解析结构化错误字段
    static func extractErrorMessage(from data: Data) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errorDict = json["error"] as? [String: Any],
               let message = errorDict["message"] as? String,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return message.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let message = json["message"] as? String,
               !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return message.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let detail = json["detail"] as? String,
               !detail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return detail.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let errorString = json["error"] as? String,
               !errorString.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return errorString.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        let raw = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return raw.isEmpty ? L10n.Errors.unknown("") : raw
    }

    /// 去除 Markdown 代码围栏标记
    private static func stripMarkdownCodeFence(from text: String) -> String {
        guard text.hasPrefix("```") else { return text }
        var lines = text.components(separatedBy: .newlines)
        if !lines.isEmpty && lines[0].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
            lines.removeFirst()
        }
        if !lines.isEmpty && lines[lines.count - 1].trimmingCharacters(in: .whitespaces) == "```" {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
