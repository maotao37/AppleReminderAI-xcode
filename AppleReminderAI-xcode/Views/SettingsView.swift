//
//  SettingsView.swift
//  AppleReminderAI
//
//  Created by mao.tao
//  应用设置视图
//

import SwiftUI
import EventKit

/// 接口连通性测试状态
private enum ConnectionTestState: Equatable {
    case testing
    case success(LLMConnectionTestResult)
    case failure(String)
}

/// 设置视图
struct SettingsView: View {
    @ObservedObject var settings = AppSettings.shared
    @ObservedObject var permissionManager = PermissionManager.shared
    @Environment(\.dismiss) var dismiss

    @State private var connectionTestState: ConnectionTestState?
    @State private var connectionTestTask: Task<Void, Never>?
    
    var body: some View {
        VStack(spacing: 0) {
            // 顶部导航栏
            HStack(alignment: .center) {
                HStack(spacing: 8) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.accentColor)
                    Text(L10n.Settings.title)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                
                Spacer()
                
                Button(L10n.Common.done) {
                    dismiss()
                }
                .buttonStyle(MacOS27PrimaryButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(
                Color(NSColor.windowBackgroundColor)
                    .opacity(0.85)
            )
            
            Divider()
                .opacity(0.5)
            
            // 设置内容滚动区
            ScrollView {
                VStack(spacing: 18) {
                    // 1. 通用设置卡片
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: L10n.Settings.general, icon: "slider.horizontal.3", iconGradient: MacOS27Theme.primaryGradient)
                        
                        VStack(spacing: 8) {
                            // 菜单栏常驻开关
                            HStack {
                                Text(L10n.Settings.menuBar)
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Toggle("", isOn: $settings.isMenuBarVisible)
                                    .labelsHidden()
                                    .toggleStyle(SwitchToggleStyle())
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.03))
                            )

                            // 历史记录保存上限
                            HStack {
                                Text(L10n.Settings.historyLimit)
                                    .font(.system(size: 13, weight: .medium))
                                Spacer()
                                Picker("", selection: $settings.historyLimit) {
                                    ForEach([10, 20, 50, 100, 200], id: \.self) { limit in
                                        Text(L10n.Settings.limitOption(limit)).tag(limit)
                                    }
                                }
                                .pickerStyle(MenuPickerStyle())
                                .frame(width: 120)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.primary.opacity(0.03))
                            )
                        }
                    }
                    .padding(14)
                    .macOS27Card(cornerRadius: 12)
                    
                    // 2. 接口服务配置卡片
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: L10n.Settings.openAISection, icon: "key.fill", iconGradient: MacOS27Theme.purpleGradient)

                        VStack(alignment: .leading, spacing: 5) {
                            Text(L10n.Settings.providerTypeField)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(.secondary)

                            Picker("", selection: $settings.llmProviderType) {
                                ForEach(LLMProviderType.allCases, id: \.self) { provider in
                                    Text(provider.displayName).tag(provider)
                                }
                            }
                            .pickerStyle(SegmentedPickerStyle())
                            .labelsHidden()
                        }

                        VStack(spacing: 10) {
                            SettingsInput(
                                label: L10n.Settings.apiKeyField,
                                text: $settings.activeAPIKey,
                                placeholder: settings.llmProviderType.apiKeyPlaceholder,
                                isSecure: true
                            )
                            SettingsInput(
                                label: L10n.Settings.baseURLField,
                                text: $settings.activeBaseURL,
                                placeholder: settings.llmProviderType.defaultBaseURL
                            )
                            SettingsInput(
                                label: L10n.Settings.modelField,
                                text: $settings.activeModel,
                                placeholder: settings.llmProviderType.defaultModel
                            )
                        }

                        if let validatedURL = settings.validatedActiveBaseURL {
                            let endpoint = LLMClient.endpointURL(
                                for: settings.llmProviderType,
                                baseURL: validatedURL
                            )
                            Text("\(L10n.Settings.endpointPreviewPrefix)\(endpoint.absoluteString)")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        HStack(alignment: .center, spacing: 10) {
                            if !settings.isLLMConfigured {
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                        .font(.system(size: 11))
                                    Text(L10n.Settings.notConfiguredWarning)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.orange)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }

                            Spacer()

                            if connectionTestState == .testing {
                                HStack(spacing: 8) {
                                    ProgressView()
                                        .controlSize(.small)
                                        .scaleEffect(0.75)
                                    Text(L10n.Settings.testingConnection)
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundColor(.secondary)
                                    Button(L10n.Settings.cancelTest) {
                                        cancelConnectionTest()
                                    }
                                    .buttonStyle(MacOS27SecondaryButtonStyle())
                                }
                            } else {
                                Button {
                                    startConnectionTest()
                                } label: {
                                    HStack(spacing: 5) {
                                        Image(systemName: "network")
                                            .font(.system(size: 11, weight: .medium))
                                        Text(L10n.Settings.testConnection)
                                    }
                                }
                                .buttonStyle(MacOS27SecondaryButtonStyle())
                            }
                        }
                        .padding(.top, 2)

                        if let connectionTestState, connectionTestState != .testing {
                            connectionTestResultView(for: connectionTestState)
                        }

                        HStack(spacing: 6) {
                            Image(systemName: "lock.shield")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                            Text(L10n.Settings.privacyNote)
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .padding(.top, 2)
                    }
                    .padding(14)
                    .macOS27Card(cornerRadius: 12)
                    .onChange(of: settings.llmProviderType) { resetConnectionTest() }
                    .onChange(of: settings.activeAPIKey) { resetConnectionTest() }
                    .onChange(of: settings.activeBaseURL) { resetConnectionTest() }
                    .onChange(of: settings.activeModel) { resetConnectionTest() }
                    
                    // 3. 系统权限卡片
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: L10n.Settings.permissions, icon: "hand.raised.fill", iconGradient: MacOS27Theme.calendarGradient)
                        
                        VStack(spacing: 8) {
                            PermissionRow(
                                title: L10n.Settings.reminderPermission,
                                status: permissionManager.reminderStatus,
                                icon: permissionManager.statusIcon(for: permissionManager.reminderStatus),
                                color: permissionManager.statusColorName(for: permissionManager.reminderStatus),
                                description: permissionManager.statusDescription(for: permissionManager.reminderStatus),
                                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders",
                                onRequest: {
                                    Task { try? await permissionManager.requestReminderAccess() }
                                }
                            )
                            
                            PermissionRow(
                                title: L10n.Settings.calendarPermission,
                                status: permissionManager.calendarStatus,
                                icon: permissionManager.statusIcon(for: permissionManager.calendarStatus),
                                color: permissionManager.statusColorName(for: permissionManager.calendarStatus),
                                description: permissionManager.statusDescription(for: permissionManager.calendarStatus),
                                settingsURL: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars",
                                onRequest: {
                                    Task { try? await permissionManager.requestCalendarAccess() }
                                }
                            )
                        }
                    }
                    .padding(14)
                    .macOS27Card(cornerRadius: 12)
                    
                    // 4. 关于卡片
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: L10n.Settings.about, icon: "info.circle.fill", iconGradient: MacOS27Theme.successGradient)
                        
                        HStack(spacing: 14) {
                            // 应用小图标徽标
                            ZStack {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(MacOS27Theme.primaryGradient)
                                    .frame(width: 44, height: 44)
                                    .shadow(color: Color.accentColor.opacity(0.2), radius: 3, x: 0, y: 1.5)
                                
                                Image(systemName: "sparkles")
                                    .font(.system(size: 22, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            
                            VStack(alignment: .leading, spacing: 3) {
                                Text("苹果提醒事项智能助理")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                
                                HStack(spacing: 8) {
                                    Text("版本 \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0")")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.secondary)
                                    
                                    Text("•")
                                        .font(.system(size: 8))
                                        .foregroundColor(.secondary)
                                    
                                    Text("作者: mao.tao")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundColor(.secondary)
                                }
                            }
                            
                            Spacer()
                        }
                        .padding(10)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.02))
                        )
                    }
                    .padding(14)
                    .macOS27Card(cornerRadius: 12)
                }
                .padding(20)
            }
        }
        .frame(width: 500, height: 640)
        .background(Color(NSColor.underPageBackgroundColor).opacity(0.5))
        .onDisappear {
            cancelConnectionTest()
        }
    }

    // MARK: - 连通性测试交互

    /// 构建测试结果提示条
    @ViewBuilder
    private func connectionTestResultView(for state: ConnectionTestState) -> some View {
        switch state {
        case .testing:
            EmptyView()
        case .success(let result):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(Color(red: 0.15, green: 0.75, blue: 0.45))
                    .font(.system(size: 12))
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(L10n.Settings.testSuccessPrefix) · \(L10n.Settings.testLatency(result.latencyMs))")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(Color(red: 0.15, green: 0.75, blue: 0.45))
                    if !result.replyPreview.isEmpty {
                        Text(result.replyPreview)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.green.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.green.opacity(0.22), lineWidth: 0.6)
            )

        case .failure(let errorMessage):
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "xmark.octagon.fill")
                    .foregroundColor(Color(red: 0.95, green: 0.30, blue: 0.35))
                    .font(.system(size: 12))
                    .padding(.top, 1)

                Text(errorMessage)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(Color(red: 0.95, green: 0.30, blue: 0.35))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.red.opacity(0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(Color.red.opacity(0.22), lineWidth: 0.6)
            )
        }
    }

    /// 发起一次接口连通性测试
    private func startConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestState = .testing
        let configuration = settings.currentLLMConfiguration

        connectionTestTask = Task {
            do {
                let result = try await LLMClient.shared.testConnection(configuration: configuration)
                guard !Task.isCancelled else { return }
                connectionTestState = .success(result)
            } catch is CancellationError {
                guard !Task.isCancelled else { return }
                connectionTestState = nil
            } catch {
                guard !Task.isCancelled else { return }
                connectionTestState = .failure(error.localizedDescription)
            }
        }
    }

    /// 取消进行中的连通性测试
    private func cancelConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestTask = nil
        if connectionTestState == .testing {
            connectionTestState = nil
        }
    }

    /// 配置变更时清理旧的测试状态
    private func resetConnectionTest() {
        connectionTestTask?.cancel()
        connectionTestTask = nil
        connectionTestState = nil
    }
}

/// 分组标题组件
struct SectionHeader: View {
    let title: String
    let icon: String
    var iconGradient: LinearGradient = MacOS27Theme.primaryGradient
    
    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(iconGradient)
                    .frame(width: 22, height: 22)
                
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.white)
            }
            
            Text(title)
                .font(.system(size: 13.5, weight: .bold, design: .rounded))
        }
    }
}

/// 设置项输入框
struct SettingsInput: View {
    let label: String
    @Binding var text: String
    let placeholder: String
    var isSecure: Bool = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(.secondary)
            
            if isSecure {
                SecureField(placeholder, text: $text)
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(NSColor.textBackgroundColor).opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 0.6)
                    )
            } else {
                TextField(placeholder, text: $text)
                    .textFieldStyle(PlainTextFieldStyle())
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color(NSColor.textBackgroundColor).opacity(0.6))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(Color.primary.opacity(0.1), lineWidth: 0.6)
                    )
            }
        }
    }
}

/// 权限行组件
struct PermissionRow: View {
    let title: String
    let status: EKAuthorizationStatus
    let icon: String
    let color: String
    let description: String
    let settingsURL: String
    let onRequest: () -> Void
    
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .foregroundColor(Color.from(name: color))
                        .font(.system(size: 10.5))
                    Text(description)
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
            }
            
            Spacer()
            
            if status == .notDetermined {
                Button(L10n.Settings.requestPermission) {
                    onRequest()
                }
                .buttonStyle(MacOS27SecondaryButtonStyle())
            } else if status == .denied || status == .restricted {
                Button(L10n.Settings.openSystemSettings) {
                    if let url = URL(string: settingsURL) {
                        NSWorkspace.shared.open(url)
                    }
                }
                .buttonStyle(MacOS27SecondaryButtonStyle())
            } else {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundColor(Color(red: 0.15, green: 0.75, blue: 0.45))
                        .font(.system(size: 13))
                    Text("已授权")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(Color(red: 0.15, green: 0.75, blue: 0.45))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(Color.green.opacity(0.08))
                )
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.03))
        )
    }
}

private extension Color {
    static func from(name: String) -> Color {
        switch name {
        case "green": return Color(red: 0.15, green: 0.75, blue: 0.45)
        case "red": return Color(red: 0.95, green: 0.30, blue: 0.35)
        case "orange": return Color.orange
        case "gray": return Color.gray
        default: return Color.secondary
        }
    }
}
