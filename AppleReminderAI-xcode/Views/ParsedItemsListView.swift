//
//  ParsedItemsListView.swift
//  AppleReminderAI
//
//  Created by mao.tao
//  解析结果列表视图
//  显示多个解析出的事项，支持展开编辑和批量操作
//

import SwiftUI
import EventKit

/// 解析结果列表视图
/// 显示所有解析出的事项卡片，支持逐个或批量创建
struct ParsedItemsListView: View {
    /// 解析出的事项数组
    @Binding var items: [ParsedItem]
    
    /// 创建单个事项回调
    var onCreateItem: (Int) -> Void
    
    /// 创建所有事项回调
    var onCreateAll: () -> Void
    
    /// 删除事项回调
    var onRemoveItem: (Int) -> Void
    
    /// 更新事项回调
    var onUpdateItem: (ParsedItem, Int) -> Void

    /// 设置事项类型回调（提醒事项/日历事件切换）
    var onSetItemType: (ItemType, Int) -> Void
    
    /// 是否正在创建
    var isCreating: Bool

    /// 批量创建进度（第 N 个 / 共 M 个）
    var creationProgress: (current: Int, total: Int)? = nil
    
    /// 可用的提醒事项列表
    var reminderLists: [EKCalendar]
    
    /// 可用的日历列表
    var calendars: [EKCalendar]
    
    /// 选中的提醒事项列表
    @Binding var selectedReminderList: EKCalendar?
    
    /// 选中的日历
    @Binding var selectedCalendar: EKCalendar?
    
    /// 当前展开编辑的事项索引
    @State private var expandedIndex: Int? = nil
    
    var body: some View {
        VStack(spacing: 12) {
            // 顶部标题和批量操作工具栏
            HStack(alignment: .center) {
                // 结果数量提示标签
                HStack(spacing: 6) {
                    Image(systemName: "list.bullet.rectangle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.accentColor)
                    Text(L10n.Main.parseResultCount(items.count))
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(.primary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.04))
                )
                
                Spacer()
                
                // 全部创建操作按钮
                if items.count > 1 {
                    Button {
                        onCreateAll()
                    } label: {
                        HStack(spacing: 5) {
                            if isCreating {
                                ProgressView()
                                    .controlSize(.small)
                                    .scaleEffect(0.7)
                                if let progress = creationProgress {
                                    Text(L10n.ParsedList.creatingProgress(progress.current, progress.total))
                                } else {
                                    Text(L10n.ParsedList.createAll)
                                }
                            } else {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(L10n.ParsedList.createAll)
                                
                                // 快捷键提示
                                Text("⇧⌘↩")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.white.opacity(0.2))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                        }
                    }
                    .buttonStyle(MacOS27PrimaryButtonStyle(gradient: MacOS27Theme.successGradient))
                    .disabled(isCreating)
                    .keyboardShortcut(.return, modifiers: [.command, .shift])
                }
            }
            .padding(.horizontal, 16)
            
            // 事项卡片滚动列表
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        ParsedItemCardView(
                            item: Binding(
                                get: { items[index] },
                                set: { onUpdateItem($0, index) }
                            ),
                            index: index,
                            isExpanded: expandedIndex == index,
                            onToggleExpand: {
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                                    expandedIndex = expandedIndex == index ? nil : index
                                }
                            },
                            onConfirm: { onCreateItem(index) },
                            onRemove: { onRemoveItem(index) },
                            onSetType: { newType in onSetItemType(newType, index) },
                            isCreating: isCreating,
                            reminderLists: reminderLists,
                            calendars: calendars,
                            selectedReminderList: $selectedReminderList,
                            selectedCalendar: $selectedCalendar
                        )
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }
}

/// 单个解析事项卡片视图
struct ParsedItemCardView: View {
    @Binding var item: ParsedItem
    var index: Int
    var isExpanded: Bool
    var onToggleExpand: () -> Void
    var onConfirm: () -> Void
    var onRemove: () -> Void
    var onSetType: (ItemType) -> Void
    var isCreating: Bool
    
    var reminderLists: [EKCalendar]
    var calendars: [EKCalendar]
    @Binding var selectedReminderList: EKCalendar?
    @Binding var selectedCalendar: EKCalendar?

    @FocusState private var focusedField: DetailEditField?

    private enum DetailEditField {
        case title
        case notes
    }

    private let menuControlWidth: CGFloat = 132
    private let groupMenuWidth: CGFloat = 188
    
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 卡片头部：摘要展示与快捷操作
            HStack(spacing: 12) {
                // 类型立体微图标
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(item.type == .calendar ? MacOS27Theme.calendarGradient : MacOS27Theme.reminderGradient)
                        .frame(width: 32, height: 32)
                        .shadow(
                            color: (item.type == .calendar ? Color.orange : Color.blue).opacity(0.25),
                            radius: 3,
                            x: 0,
                            y: 1.5
                        )
                    
                    Image(systemName: item.type.icon)
                        .foregroundColor(.white)
                        .font(.system(size: 14, weight: .semibold))
                }
                
                // 核心标题与状态标签
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.title)
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    
                    // 属性徽标集群
                    HStack(spacing: 6) {
                        if item.dueDate != nil {
                            MacOS27Badge(
                                text: item.type == .calendar ? item.formattedDateRange : item.formattedDueDate,
                                icon: "clock",
                                foregroundColor: .secondary,
                                backgroundColor: Color.primary.opacity(0.05)
                            )
                        }
                        
                        if item.recurrence != .none {
                            MacOS27Badge(
                                text: item.recurrenceSummary,
                                icon: item.recurrence.icon,
                                foregroundColor: Color(red: 0.65, green: 0.35, blue: 0.95),
                                backgroundColor: Color.purple.opacity(0.08)
                            )
                        }

                        if let groupName = item.targetGroupName {
                            MacOS27Badge(
                                text: groupName,
                                icon: "folder.fill",
                                foregroundColor: Color(red: 0.10, green: 0.65, blue: 0.70),
                                backgroundColor: Color.teal.opacity(0.08)
                            )
                        }

                        if item.confidence < 0.7 {
                            MacOS27Badge(
                                text: L10n.ParsedList.lowConfidence,
                                icon: "exclamationmark.triangle.fill",
                                foregroundColor: Color.orange,
                                backgroundColor: Color.orange.opacity(0.08)
                            )
                        }
                    }
                }
                
                Spacer()
                
                // 操作按钮组
                HStack(spacing: 6) {
                    // 删除按钮
                    Button {
                        onRemove()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(MacOS27CircleIconButtonStyle(
                        tintColor: .secondary,
                        activeTintColor: Color(red: 0.95, green: 0.30, blue: 0.35),
                        diameter: 26
                    ))
                    .help(L10n.Common.remove)
                    
                    // 展开/收起详情按钮
                    Button {
                        onToggleExpand()
                    } label: {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .buttonStyle(MacOS27CircleIconButtonStyle(diameter: 26))
                    .help(isExpanded ? L10n.Common.collapseEdit : L10n.Common.expandEdit)
                    
                    // 快速创建确认按钮
                    Button {
                        onConfirm()
                    } label: {
                        if isCreating {
                            ProgressView()
                                .controlSize(.small)
                                .scaleEffect(0.65)
                        } else {
                            Image(systemName: "plus")
                                .font(.system(size: 12, weight: .bold))
                        }
                    }
                    .buttonStyle(MacOS27CircleIconButtonStyle(
                        tintColor: Color(red: 0.15, green: 0.75, blue: 0.45),
                        activeTintColor: .white,
                        diameter: 26
                    ))
                    .disabled(isCreating)
                    .help(L10n.Common.createThisItem)
                }
            }
            .padding(12)
            .contentShape(Rectangle())
            .onTapGesture {
                onToggleExpand()
            }
            
            // 展开状态的详细编辑面板
            if isExpanded {
                Divider()
                    .opacity(0.45)
                
                VStack(alignment: .leading, spacing: 10) {
                    // 1. 基础信息区块（类型切换与标题）
                    DetailSectionCard {
                        DetailFormRow(
                            label: L10n.ParsedList.type,
                            icon: "square.grid.2x2.fill",
                            iconColor: themeTintColor
                        ) {
                            ItemTypeSegmentedControl(
                                selection: item.type,
                                onSelect: onSetType
                            )
                        }

                        DetailSectionDivider()

                        DetailFieldBlock(
                            label: L10n.ParsedList.titleField,
                            icon: "textformat",
                            iconColor: themeTintColor
                        ) {
                            TextField(L10n.ParsedList.titlePlaceholder, text: $item.title)
                                .focused($focusedField, equals: .title)
                                .macOS27InputField(isFocused: focusedField == .title)
                        }
                    }

                    // 2. 时间安排区块
                    DetailSectionCard {
                        DetailFormRow(
                            label: L10n.ParsedList.allDay,
                            icon: "sun.max.fill",
                            iconColor: Color(red: 0.96, green: 0.62, blue: 0.16)
                        ) {
                            Toggle("", isOn: Binding(
                                get: { item.isAllDay },
                                set: { item = ScheduleNormalizer.settingAllDay($0, for: item) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                        }

                        DetailSectionDivider()

                        DetailFormRow(
                            label: item.type == .calendar ? L10n.ParsedList.startTime : L10n.ParsedList.reminderTime,
                            icon: "clock.fill",
                            iconColor: themeTintColor
                        ) {
                            DatePicker("", selection: Binding(
                                get: { item.dueDate ?? Date() },
                                set: {
                                    item.dueDate = $0
                                    item = ScheduleNormalizer.normalize(item)
                                }
                            ), displayedComponents: item.isAllDay ? [.date] : [.date, .hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.stepperField)
                        }

                        if item.type == .calendar {
                            DetailSectionDivider()

                            DetailFormRow(
                                label: L10n.ParsedList.endTime,
                                icon: "clock.badge.checkmark.fill",
                                iconColor: Color(red: 0.95, green: 0.40, blue: 0.22)
                            ) {
                                DatePicker("", selection: Binding(
                                    get: { item.endDate ?? (item.dueDate?.addingTimeInterval(3600) ?? Date()) },
                                    set: {
                                        item.endDate = $0
                                        item = ScheduleNormalizer.normalize(item)
                                    }
                                ), displayedComponents: item.isAllDay ? [.date] : [.date, .hourAndMinute])
                                .labelsHidden()
                                .datePickerStyle(.stepperField)
                            }
                        }
                    }

                    // 3. 优先级、提醒与重复规则区块
                    DetailSectionCard {
                        DetailFormRow(
                            label: L10n.ParsedList.priority,
                            icon: "flag.fill",
                            iconColor: priorityColor(for: item.priority)
                        ) {
                            MacOS27MenuPicker(
                                selection: Binding(
                                    get: { item.priority },
                                    set: { item.priority = $0 }
                                ),
                                options: Priority.allCases.map {
                                    MacOS27MenuOption(
                                        value: $0,
                                        title: $0.displayName,
                                        dotColor: priorityColor(for: $0)
                                    )
                                },
                                width: menuControlWidth
                            )
                        }

                        DetailSectionDivider()

                        DetailFormRow(
                            label: L10n.ParsedList.alert,
                            icon: "bell.fill",
                            iconColor: Color(red: 0.96, green: 0.56, blue: 0.18)
                        ) {
                            HStack(spacing: 8) {
                                if ScheduleNormalizer.isAlertEnabled(for: item), item.dueDate != nil {
                                    alertOffsetPicker
                                }

                                Toggle("", isOn: Binding(
                                    get: { ScheduleNormalizer.isAlertEnabled(for: item) },
                                    set: {
                                        item.alertEnabled = $0
                                        if $0 && item.alertOffsetMinutes == nil {
                                            item.alertOffsetMinutes = ScheduleNormalizer.defaultAlertOffset(for: item)
                                        }
                                    }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                            }
                        }

                        DetailSectionDivider()

                        DetailFormRow(
                            label: L10n.ParsedList.recurrence,
                            icon: "repeat",
                            iconColor: Color(red: 0.60, green: 0.34, blue: 0.94)
                        ) {
                            HStack(spacing: 8) {
                                if item.recurrence != .none && item.recurrence != .weekdays && item.recurrence != .biweekly {
                                    MacOS27StepperField(
                                        value: Binding(
                                            get: { item.recurrenceInterval ?? 1 },
                                            set: { item.recurrenceInterval = $0 }
                                        ),
                                        range: 1...30,
                                        title: { L10n.ParsedList.interval($0) },
                                        width: 108
                                    )
                                }

                                MacOS27MenuPicker(
                                    selection: $item.recurrence,
                                    options: RecurrenceRule.allCases.map { MacOS27MenuOption(value: $0, title: $0.rawValue) },
                                    width: menuControlWidth
                                )
                            }
                        }

                        // 按星期重复细节
                        if item.recurrence == .weekly {
                            DetailSectionDivider()

                            DetailFormRow(
                                label: L10n.ParsedList.repeatOn,
                                icon: "calendar.day.timeline.left",
                                iconColor: Color(red: 0.60, green: 0.34, blue: 0.94)
                            ) {
                                WeekdaySelectionView(selection: Binding(
                                    get: { item.recurrenceWeekdays ?? [] },
                                    set: { item.recurrenceWeekdays = $0 }
                                ))
                            }
                        }

                        // 每月重复细节
                        if item.recurrence == .monthly {
                            DetailSectionDivider()

                            MonthlyRecurrenceEditor(item: $item, menuWidth: menuControlWidth)
                        }

                        // 每年重复细节
                        if item.recurrence == .yearly {
                            DetailSectionDivider()

                            YearlyRecurrenceEditor(item: $item)
                        }

                        // 重复截止日期
                        if item.recurrence != .none {
                            DetailSectionDivider()

                            DetailFormRow(
                                label: L10n.ParsedList.recurrenceEndToggle,
                                icon: "calendar.badge.minus",
                                iconColor: Color(red: 0.55, green: 0.45, blue: 0.78)
                            ) {
                                HStack(spacing: 8) {
                                    if let recurrenceEndDate = item.recurrenceEndDate {
                                        DatePicker("", selection: Binding(
                                            get: { recurrenceEndDate },
                                            set: { item.recurrenceEndDate = $0 }
                                        ), displayedComponents: .date)
                                        .labelsHidden()
                                        .datePickerStyle(.stepperField)
                                    }

                                    Toggle("", isOn: Binding(
                                        get: { item.recurrenceEndDate != nil },
                                        set: { item.recurrenceEndDate = $0 ? (item.dueDate ?? Date()) : nil }
                                    ))
                                    .labelsHidden()
                                    .toggleStyle(.switch)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }

                    // 4. 存储位置与备注区块
                    DetailSectionCard {
                        DetailFormRow(
                            label: item.type == .reminder ? L10n.ParsedList.saveToReminderList : L10n.ParsedList.saveToCalendar,
                            icon: item.type == .reminder ? "folder.fill" : "calendar",
                            iconColor: selectedGroupColor ?? Color(red: 0.12, green: 0.65, blue: 0.68)
                        ) {
                            if availableGroups.isEmpty {
                                Label(L10n.ParsedList.permissionPendingGroup, systemImage: "lock.fill")
                                    .font(.system(size: 11.5))
                                    .foregroundColor(.secondary)
                            } else {
                                MacOS27MenuPicker(
                                    selection: targetGroupBinding,
                                    options: availableGroups.map {
                                        MacOS27MenuOption(
                                            value: Optional($0.calendarIdentifier),
                                            title: $0.title,
                                            dotColor: calendarColor(for: $0)
                                        )
                                    },
                                    placeholder: L10n.Common.notSet,
                                    width: groupMenuWidth
                                )
                            }
                        }

                        DetailSectionDivider()

                        DetailFieldBlock(
                            label: L10n.ParsedList.notes,
                            icon: "note.text",
                            iconColor: Color.secondary
                        ) {
                            TextField(L10n.Common.optional, text: Binding(
                                get: { item.notes ?? "" },
                                set: { item.notes = $0.isEmpty ? nil : $0 }
                            ))
                            .focused($focusedField, equals: .notes)
                            .macOS27InputField(isFocused: focusedField == .notes)
                        }
                    }

                    if item.type == .calendar && item.dueDate == nil {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11))
                            Text(L10n.ParsedList.calendarNeedsDate)
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundColor(.orange)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: MacOS27Theme.controlCornerRadius, style: .continuous)
                                .fill(Color.orange.opacity(0.08))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: MacOS27Theme.controlCornerRadius, style: .continuous)
                                .stroke(Color.orange.opacity(0.22), lineWidth: 0.6)
                        )
                    }
                    
                    // 确认创建主操作按钮
                    Button {
                        onConfirm()
                    } label: {
                        HStack(spacing: 6) {
                            if isCreating {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "plus.circle.fill")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            Text(L10n.ParsedList.confirmCreate(typeName: item.type.rawValue))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                        }
                    }
                    .buttonStyle(MacOS27PrimaryButtonStyle(
                        gradient: item.type == .calendar ? MacOS27Theme.calendarGradient : MacOS27Theme.primaryGradient,
                        isFullWidth: true
                    ))
                    .disabled(isCreating || item.title.isEmpty || (item.type == .calendar && item.dueDate == nil))
                    .padding(.top, 2)
                }
                .padding(14)
                .background(Color.primary.opacity(0.018))
            }
        }
        .macOS27Card(cornerRadius: 12, isSelected: isExpanded)
    }

    private var themeTintColor: Color {
        item.type == .calendar
            ? Color(red: 0.96, green: 0.42, blue: 0.22)
            : Color(red: 0.14, green: 0.50, blue: 0.96)
    }

    private var availableGroups: [EKCalendar] {
        item.type == .reminder ? reminderLists : calendars
    }

    private var selectedGroupColor: Color? {
        let currentID = targetGroupBinding.wrappedValue
        guard let group = availableGroups.first(where: { $0.calendarIdentifier == currentID }) else {
            return nil
        }
        return calendarColor(for: group)
    }

    private func calendarColor(for calendar: EKCalendar) -> Color {
        if let cgColor = calendar.cgColor {
            return Color(cgColor: cgColor)
        }
        return themeTintColor
    }

    private func priorityColor(for priority: Priority) -> Color {
        switch priority {
        case .high:
            return Color(red: 0.94, green: 0.28, blue: 0.34)
        case .medium:
            return Color(red: 0.96, green: 0.58, blue: 0.18)
        case .low:
            return Color(red: 0.16, green: 0.54, blue: 0.96)
        case .none:
            return Color.secondary.opacity(0.65)
        }
    }

    private var targetGroupBinding: Binding<String?> {
        Binding(
            get: {
                item.targetGroupIdentifier
                    ?? (item.type == .reminder
                        ? selectedReminderList?.calendarIdentifier
                        : selectedCalendar?.calendarIdentifier)
            },
            set: { identifier in
                item.targetGroupIdentifier = identifier
                item.targetGroupName = availableGroups.first(where: { $0.calendarIdentifier == identifier })?.title
            }
        )
    }
    /// 提醒提前量选择器
    private var alertOffsetPicker: some View {
        let currentOffset = item.alertOffsetMinutes ?? ScheduleNormalizer.defaultAlertOffset(for: item)
        return MacOS27MenuPicker(
            selection: Binding(
                get: { currentOffset },
                set: { item.alertOffsetMinutes = $0 }
            ),
            options: alertOffsetOptions(including: currentOffset),
            width: menuControlWidth
        )
    }

    /// 生成提醒提前量选项（若当前值为自定义分钟数则一并保留）
    private func alertOffsetOptions(including currentOffset: Int) -> [MacOS27MenuOption<Int>] {
        var presets: [MacOS27MenuOption<Int>] = [
            MacOS27MenuOption(value: 0, title: L10n.ParsedList.alertOnTime),
            MacOS27MenuOption(value: -5, title: L10n.ParsedList.minutesEarly(5)),
            MacOS27MenuOption(value: -15, title: L10n.ParsedList.minutesEarly(15)),
            MacOS27MenuOption(value: -30, title: L10n.ParsedList.minutesEarly(30)),
            MacOS27MenuOption(value: -60, title: L10n.ParsedList.alertEarly1Hour),
            MacOS27MenuOption(value: -1440, title: L10n.ParsedList.alertEarly1Day)
        ]
        if !presets.contains(where: { $0.value == currentOffset }) {
            let label = currentOffset == 0
                ? L10n.ParsedList.alertOnTime
                : L10n.ParsedList.minutesEarly(abs(currentOffset))
            presets.append(MacOS27MenuOption(value: currentOffset, title: label))
            presets.sort { $0.value > $1.value }
        }
        return presets
    }
}

/// 详情分区卡片容器
private struct DetailSectionCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .macOS27SectionCard()
    }
}

/// 自定义事项类型胶囊分段切换器
private struct ItemTypeSegmentedControl: View {
    let selection: ItemType
    let onSelect: (ItemType) -> Void

    var body: some View {
        HStack(spacing: 3) {
            ForEach(ItemType.allCases, id: \.self) { type in
                let isSelected = selection == type
                Button {
                    guard !isSelected else { return }
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.8)) {
                        onSelect(type)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: type.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(type.rawValue)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium, design: .rounded))
                    }
                    .foregroundColor(isSelected ? .white : .secondary)
                    .padding(.horizontal, 10)
                    .frame(height: 24)
                    .background(
                        Group {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(type == .calendar ? MacOS27Theme.calendarGradient : MacOS27Theme.reminderGradient)
                                    .shadow(
                                        color: (type == .calendar ? Color.orange : Color.blue).opacity(0.28),
                                        radius: 2.5,
                                        x: 0,
                                        y: 1
                                    )
                            } else {
                                Color.clear
                            }
                        }
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 0.6)
        )
    }
}

/// 详情水平对齐表单行（左侧微图标与标签，右侧控件右对齐）
private struct DetailFormRow<Content: View>: View {
    let label: String
    var icon: String? = nil
    var iconColor: Color = .accentColor
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if !label.isEmpty {
                HStack(spacing: 8) {
                    if let icon {
                        MacOS27RowIcon(systemName: icon, tint: iconColor)
                    }
                    Text(label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.primary.opacity(0.84))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            content()
        }
        .padding(.vertical, 6)
        .frame(minHeight: 36)
    }
}

/// 详情纵向输入区块（上标签，下全宽输入框）
private struct DetailFieldBlock<Content: View>: View {
    let label: String
    var icon: String? = nil
    var iconColor: Color = .accentColor
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                if let icon {
                    MacOS27RowIcon(systemName: icon, tint: iconColor)
                }
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.primary.opacity(0.84))
            }

            content()
        }
        .padding(.vertical, 8)
    }
}

/// 分区内部统一分割线
private struct DetailSectionDivider: View {
    var body: some View {
        Divider()
            .opacity(0.45)
    }
}

/// 星期多选器组件
private struct WeekdaySelectionView: View {
    @Binding var selection: [Int]
    private let labels = L10n.RecurrenceDisplay.weekdayShort

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...7, id: \.self) { day in
                let isSelected = selection.contains(day)
                Button {
                    if isSelected {
                        selection.removeAll { $0 == day }
                    } else {
                        selection.append(day)
                        selection.sort()
                    }
                } label: {
                    Text(labels[day - 1])
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(isSelected ? MacOS27Theme.primaryGradient : LinearGradient(colors: [Color.primary.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                        )
                        .foregroundColor(isSelected ? .white : .primary)
                        .overlay(
                            Circle()
                                .stroke(isSelected ? Color.white.opacity(0.3) : Color.primary.opacity(0.08), lineWidth: 0.5)
                        )
                        .shadow(
                            color: isSelected ? Color.accentColor.opacity(0.28) : Color.clear,
                            radius: 3,
                            x: 0,
                            y: 1
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// 每月重复细节配置
private struct MonthlyRecurrenceEditor: View {
    @Binding var item: ParsedItem
    var menuWidth: CGFloat
    private let weekdayLabels = L10n.RecurrenceDisplay.weekdays

    private var mode: Int {
        if item.recurrenceSetPosition != nil,
           let weekdays = item.recurrenceWeekdays, !weekdays.isEmpty {
            return 2
        }
        if let days = item.recurrenceDaysOfMonth, !days.isEmpty {
            return 1
        }
        return 0
    }

    private var modeOptions: [MacOS27MenuOption<Int>] {
        [
            MacOS27MenuOption(value: 0, title: L10n.ParsedList.monthlyPlain),
            MacOS27MenuOption(value: 1, title: L10n.ParsedList.monthlyByDate),
            MacOS27MenuOption(value: 2, title: L10n.ParsedList.monthlyByNthWeekday)
        ]
    }

    private var ordinalOptions: [MacOS27MenuOption<Int>] {
        [
            MacOS27MenuOption(value: 1, title: L10n.ParsedList.nthFirst),
            MacOS27MenuOption(value: 2, title: L10n.ParsedList.nthSecond),
            MacOS27MenuOption(value: 3, title: L10n.ParsedList.nthThird),
            MacOS27MenuOption(value: 4, title: L10n.ParsedList.nthFourth),
            MacOS27MenuOption(value: -1, title: L10n.ParsedList.nthLast)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            DetailFormRow(
                label: L10n.ParsedList.monthlyRule,
                icon: "calendar.badge.clock",
                iconColor: Color(red: 0.60, green: 0.34, blue: 0.94)
            ) {
                MacOS27MenuPicker(
                    selection: Binding(get: { mode }, set: { switchMode($0) }),
                    options: modeOptions,
                    width: menuWidth
                )
            }

            if mode == 1 {
                DetailFormRow(label: "") {
                    MacOS27StepperField(
                        value: Binding(
                            get: { item.recurrenceDaysOfMonth?.first ?? 15 },
                            set: { item.recurrenceDaysOfMonth = [$0] }
                        ),
                        range: 1...31,
                        title: { L10n.ParsedList.monthlyByDateNth($0) },
                        width: menuWidth
                    )
                }
            } else if mode == 2 {
                DetailFormRow(label: "") {
                    HStack(spacing: 8) {
                        MacOS27MenuPicker(
                            selection: Binding(
                                get: { item.recurrenceSetPosition ?? -1 },
                                set: { item.recurrenceSetPosition = $0 }
                            ),
                            options: ordinalOptions,
                            width: 96
                        )

                        MacOS27MenuPicker(
                            selection: Binding(
                                get: { item.recurrenceWeekdays?.first ?? 5 },
                                set: { item.recurrenceWeekdays = [$0] }
                            ),
                            options: (1...7).map { MacOS27MenuOption(value: $0, title: weekdayLabels[$0 - 1]) },
                            width: 96
                        )
                    }
                }
            }
        }
    }

    private func switchMode(_ newMode: Int) {
        switch newMode {
        case 1:
            item.recurrenceDaysOfMonth = [item.recurrenceDaysOfMonth?.first ?? 15]
            item.recurrenceSetPosition = nil
            item.recurrenceWeekdays = nil
        case 2:
            item.recurrenceSetPosition = item.recurrenceSetPosition ?? -1
            item.recurrenceWeekdays = [item.recurrenceWeekdays?.first ?? 5]
            item.recurrenceDaysOfMonth = nil
        default:
            item.recurrenceDaysOfMonth = nil
            item.recurrenceSetPosition = nil
            item.recurrenceWeekdays = nil
        }
    }
}

/// 每年重复细节配置
private struct YearlyRecurrenceEditor: View {
    @Binding var item: ParsedItem

    var body: some View {
        DetailFormRow(
            label: L10n.ParsedList.yearlyOn,
            icon: "calendar.badge.clock",
            iconColor: Color(red: 0.60, green: 0.34, blue: 0.94)
        ) {
            HStack(spacing: 8) {
                MacOS27StepperField(
                    value: Binding(
                        get: { item.recurrenceMonthsOfYear?.first ?? 3 },
                        set: { item.recurrenceMonthsOfYear = [$0] }
                    ),
                    range: 1...12,
                    title: { L10n.ParsedList.monthNumber($0) },
                    width: 96
                )

                MacOS27StepperField(
                    value: Binding(
                        get: { item.recurrenceDaysOfMonth?.first ?? 5 },
                        set: { item.recurrenceDaysOfMonth = [$0] }
                    ),
                    range: 1...31,
                    title: { L10n.ParsedList.dayNumber($0) },
                    width: 96
                )
            }
        }
    }
}
