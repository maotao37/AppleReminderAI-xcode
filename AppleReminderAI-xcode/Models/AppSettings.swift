//
//  AppSettings.swift
//  AppleReminderAI
//
//  Created by mao.tao
//  应用设置模型
//

import Foundation
import Combine
import AppKit

/// 解析模式枚举
enum ParserMode: String, CaseIterable, Codable {
    case native = "原生解析"
    case openAI = "AI解析"
    
    var description: String {
        switch self {
        case .native:
            return "使用系统内置的自然语言处理，离线可用"
        case .openAI:
            return "使用远程或本地接口进行智能解析，需要网络连接"
        }
    }
    
    var icon: String {
        switch self {
        case .native:
            return "cpu"
        case .openAI:
            return "brain"
        }
    }
}

/// 接口调用协议类型
enum LLMProviderType: String, CaseIterable, Codable {
    case openAI = "openai"
    case anthropic = "anthropic"

    /// 界面展示名称
    var displayName: String {
        switch self {
        case .openAI:
            return L10n.Settings.providerOpenAI
        case .anthropic:
            return L10n.Settings.providerAnthropic
        }
    }

    /// 默认服务地址
    var defaultBaseURL: String {
        switch self {
        case .openAI:
            return "https://api.openai.com/v1"
        case .anthropic:
            return "https://api.anthropic.com"
        }
    }

    /// 默认模型标识
    var defaultModel: String {
        switch self {
        case .openAI:
            return "gpt-4o-mini"
        case .anthropic:
            return "claude-sonnet-4-5"
        }
    }

    /// 密钥输入框占位提示
    var apiKeyPlaceholder: String {
        switch self {
        case .openAI:
            return "sk-..."
        case .anthropic:
            return "sk-ant-..."
        }
    }
}

/// 接口调用完整配置快照
struct LLMConfiguration: Equatable {
    let providerType: LLMProviderType
    let apiKey: String
    let baseURL: String
    let model: String

    /// 去除首尾空白后的密钥
    var trimmedAPIKey: String {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 去除首尾空白后的服务地址
    var trimmedBaseURL: String {
        baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 去除首尾空白后的模型标识
    var trimmedModel: String {
        model.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 校验并解析为 URL（支持 HTTP 与 HTTPS）
    var validatedBaseURL: URL? {
        AppSettings.validatedURL(from: baseURL)
    }

    /// 配置是否完整有效
    var isComplete: Bool {
        !trimmedAPIKey.isEmpty && validatedBaseURL != nil && !trimmedModel.isEmpty
    }
}

/// 应用设置模型
/// 使用 @AppStorage 持久化存储
class AppSettings: ObservableObject {
    // MARK: - 存储键
    private enum Keys {
        static let parserMode = "parserMode"
        static let llmProviderType = "llmProviderType"
        static let openAIAPIKey = "openAIAPIKey"
        static let openAIBaseURL = "openAIBaseURL"
        static let openAIModel = "openAIModel"
        static let anthropicBaseURL = "anthropicBaseURL"
        static let anthropicModel = "anthropicModel"
        static let defaultReminderListID = "defaultReminderListID"
        static let defaultCalendarID = "defaultCalendarID"
        static let isMenuBarVisible = "isMenuBarVisible"
        static let historyLimit = "historyLimit"
    }

    private static let openAIKeychainAccount = "openAIAPIKey"
    private static let anthropicKeychainAccount = "anthropicAPIKey"
    
    // MARK: - 单例
    static let shared = AppSettings()
    
    private let defaults = UserDefaults.standard

    /// Combine 订阅存储
    private var cancellables = Set<AnyCancellable>()
    
    // MARK: - 解析设置
    
    /// 当前解析模式
    @Published var parserMode: ParserMode {
        didSet {
            defaults.set(parserMode.rawValue, forKey: Keys.parserMode)
        }
    }

    /// 当前选择的接口调用协议类型
    @Published var llmProviderType: LLMProviderType {
        didSet {
            defaults.set(llmProviderType.rawValue, forKey: Keys.llmProviderType)
        }
    }
    
    // MARK: - OpenAI 兼容配置
    
    /// OpenAI 兼容协议密钥
    /// 注意：Keychain 写入经防抖后执行，避免输入每个字符都触发一次磁盘加密写入
    @Published var openAIAPIKey: String
    
    /// OpenAI 兼容协议服务地址
    @Published var openAIBaseURL: String {
        didSet {
            defaults.set(openAIBaseURL, forKey: Keys.openAIBaseURL)
        }
    }
    
    /// OpenAI 兼容协议模型标识
    @Published var openAIModel: String {
        didSet {
            defaults.set(openAIModel, forKey: Keys.openAIModel)
        }
    }

    // MARK: - Anthropic 兼容配置

    /// Anthropic 兼容协议密钥
    @Published var anthropicAPIKey: String

    /// Anthropic 兼容协议服务地址
    @Published var anthropicBaseURL: String {
        didSet {
            defaults.set(anthropicBaseURL, forKey: Keys.anthropicBaseURL)
        }
    }

    /// Anthropic 兼容协议模型标识
    @Published var anthropicModel: String {
        didSet {
            defaults.set(anthropicModel, forKey: Keys.anthropicModel)
        }
    }
    
    // MARK: - 状态栏设置
    
    /// 是否在状态栏显示
    @Published var isMenuBarVisible: Bool {
        didSet {
            defaults.set(isMenuBarVisible, forKey: Keys.isMenuBarVisible)
        }
    }
    
    // MARK: - 默认列表设置
    
    /// 默认提醒事项列表 ID
    @Published var defaultReminderListID: String? {
        didSet {
            defaults.set(defaultReminderListID, forKey: Keys.defaultReminderListID)
        }
    }
    
    /// 默认日历 ID
    @Published var defaultCalendarID: String? {
        didSet {
            defaults.set(defaultCalendarID, forKey: Keys.defaultCalendarID)
        }
    }

    // MARK: - 历史记录设置

    /// 历史记录保留条数上限
    @Published var historyLimit: Int {
        didSet {
            defaults.set(historyLimit, forKey: Keys.historyLimit)
        }
    }
    
    // MARK: - 初始化
    
    private init() {
        // 从 UserDefaults 加载设置
        let modeRaw = defaults.string(forKey: Keys.parserMode) ?? ParserMode.native.rawValue
        self.parserMode = ParserMode(rawValue: modeRaw) ?? .native

        let providerRaw = defaults.string(forKey: Keys.llmProviderType) ?? LLMProviderType.openAI.rawValue
        self.llmProviderType = LLMProviderType(rawValue: providerRaw) ?? .openAI
        
        let legacyAPIKey = defaults.string(forKey: Keys.openAIAPIKey) ?? ""
        let keychainAPIKey = KeychainStore.string(for: Self.openAIKeychainAccount)
        self.openAIAPIKey = keychainAPIKey ?? legacyAPIKey
        if !legacyAPIKey.isEmpty {
            if keychainAPIKey == nil {
                KeychainStore.set(legacyAPIKey, for: Self.openAIKeychainAccount)
            }
            defaults.removeObject(forKey: Keys.openAIAPIKey)
        }
        self.openAIBaseURL = defaults.string(forKey: Keys.openAIBaseURL) ?? LLMProviderType.openAI.defaultBaseURL
        self.openAIModel = defaults.string(forKey: Keys.openAIModel) ?? LLMProviderType.openAI.defaultModel

        self.anthropicAPIKey = KeychainStore.string(for: Self.anthropicKeychainAccount) ?? ""
        self.anthropicBaseURL = defaults.string(forKey: Keys.anthropicBaseURL) ?? LLMProviderType.anthropic.defaultBaseURL
        self.anthropicModel = defaults.string(forKey: Keys.anthropicModel) ?? LLMProviderType.anthropic.defaultModel

        self.isMenuBarVisible = defaults.object(forKey: Keys.isMenuBarVisible) as? Bool ?? true
        
        self.defaultReminderListID = defaults.string(forKey: Keys.defaultReminderListID)
        self.defaultCalendarID = defaults.string(forKey: Keys.defaultCalendarID)
        self.historyLimit = defaults.object(forKey: Keys.historyLimit) as? Int ?? 50

        setupAPIKeyPersistence()
    }

    /// 密钥防抖写入 Keychain：停止输入 0.5 秒或应用退出时落盘
    private func setupAPIKeyPersistence() {
        $openAIAPIKey
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { value in
                KeychainStore.set(value, for: Self.openAIKeychainAccount)
            }
            .store(in: &cancellables)

        $anthropicAPIKey
            .dropFirst()
            .removeDuplicates()
            .debounce(for: .seconds(0.5), scheduler: DispatchQueue.main)
            .sink { value in
                KeychainStore.set(value, for: Self.anthropicKeychainAccount)
            }
            .store(in: &cancellables)

        // 退出时立即落盘，避免防抖窗口内的最后输入丢失
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in
                guard let self = self else { return }
                KeychainStore.set(self.openAIAPIKey, for: Self.openAIKeychainAccount)
                KeychainStore.set(self.anthropicAPIKey, for: Self.anthropicKeychainAccount)
            }
            .store(in: &cancellables)
    }
    
    // MARK: - 便捷方法

    /// 当前激活协议对应的密钥（供设置界面双向绑定）
    var activeAPIKey: String {
        get {
            switch llmProviderType {
            case .openAI: return openAIAPIKey
            case .anthropic: return anthropicAPIKey
            }
        }
        set {
            switch llmProviderType {
            case .openAI: openAIAPIKey = newValue
            case .anthropic: anthropicAPIKey = newValue
            }
        }
    }

    /// 当前激活协议对应的服务地址（供设置界面双向绑定）
    var activeBaseURL: String {
        get {
            switch llmProviderType {
            case .openAI: return openAIBaseURL
            case .anthropic: return anthropicBaseURL
            }
        }
        set {
            switch llmProviderType {
            case .openAI: openAIBaseURL = newValue
            case .anthropic: anthropicBaseURL = newValue
            }
        }
    }

    /// 当前激活协议对应的模型标识（供设置界面双向绑定）
    var activeModel: String {
        get {
            switch llmProviderType {
            case .openAI: return openAIModel
            case .anthropic: return anthropicModel
            }
        }
        set {
            switch llmProviderType {
            case .openAI: openAIModel = newValue
            case .anthropic: anthropicModel = newValue
            }
        }
    }

    /// 获取当前生效的接口调用配置快照
    var currentLLMConfiguration: LLMConfiguration {
        LLMConfiguration(
            providerType: llmProviderType,
            apiKey: activeAPIKey,
            baseURL: activeBaseURL,
            model: activeModel
        )
    }

    /// 检查当前所选接口配置是否完整有效
    var isLLMConfigured: Bool {
        currentLLMConfiguration.isComplete
    }

    /// 检查 OpenAI 兼容配置是否有效（保留兼容属性）
    var isOpenAIConfigured: Bool {
        !openAIAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && validatedOpenAIBaseURL != nil
    }

    /// 校验当前激活服务地址（支持 HTTP 与 HTTPS）
    var validatedActiveBaseURL: URL? {
        Self.validatedURL(from: activeBaseURL)
    }

    /// 校验 OpenAI 服务地址（支持 HTTP 与 HTTPS，保留兼容属性）
    var validatedOpenAIBaseURL: URL? {
        Self.validatedURL(from: openAIBaseURL)
    }

    /// 校验并解析接口基础地址：支持 http 与 https 协议，且必须包含非空主机名
    static func validatedURL(from rawURL: String) -> URL? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty else {
            return nil
        }

        guard scheme == "https" || scheme == "http" else { return nil }
        return url
    }
    
    /// 重置所有设置为默认值
    func resetToDefaults() {
        parserMode = .native
        llmProviderType = .openAI
        openAIAPIKey = ""
        openAIBaseURL = LLMProviderType.openAI.defaultBaseURL
        openAIModel = LLMProviderType.openAI.defaultModel
        anthropicAPIKey = ""
        anthropicBaseURL = LLMProviderType.anthropic.defaultBaseURL
        anthropicModel = LLMProviderType.anthropic.defaultModel
        isMenuBarVisible = true
        defaultReminderListID = nil
        defaultCalendarID = nil
        historyLimit = 50
    }
}
