import SwiftUI

struct AlarmsView: View {
    @EnvironmentObject private var appState: AppState
    @State private var draftAlarms: [BandAlarm] = []
    @State private var editingAlarm: BandAlarm?
    @State private var showAddSheet = false

    private let dayLabels: [(Int, String)] = [
        (1, "T2"), (2, "T3"), (3, "T4"), (4, "T5"), (5, "T6"), (6, "T7"), (7, "CN")
    ]

    var body: some View {
        List {
            ForEach($draftAlarms) { $alarm in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(alarm.formattedTime)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                        Text("\(alarm.label) · \(alarm.repeatDescription)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: $alarm.isEnabled)
                        .labelsHidden()
                        .tint(Theme.cyan)
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    editingAlarm = alarm
                }
                .listRowBackground(Theme.cardBackground)
            }
            .onDelete { indexSet in
                draftAlarms.remove(atOffsets: indexSet)
                reindexAlarms()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Báo thức")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        showAddSheet = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button("Đồng bộ") {
                        Task { await appState.saveAndSyncAlarms(draftAlarms) }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Theme.mint)
                }
            }
        }
        .onAppear {
            draftAlarms = appState.alarms
        }
        .sheet(isPresented: $showAddSheet) {
            AlarmEditorSheet(
                alarm: BandAlarm(index: draftAlarms.count, hour: 7, minute: 0, isEnabled: true, repeatDays: [1, 2, 3, 4, 5], label: "Báo thức mới"),
                dayLabels: dayLabels
            ) { newAlarm in
                draftAlarms.append(newAlarm)
                reindexAlarms()
            }
        }
        .sheet(item: $editingAlarm) { selected in
            AlarmEditorSheet(alarm: selected, dayLabels: dayLabels) { updated in
                if let idx = draftAlarms.firstIndex(where: { $0.id == updated.id }) {
                    draftAlarms[idx] = updated
                }
            }
        }
    }

    private func reindexAlarms() {
        for i in draftAlarms.indices {
            draftAlarms[i].index = i
        }
    }
}

private struct AlarmEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var alarm: BandAlarm
    @State private var selectedDate: Date = Date()
    let dayLabels: [(Int, String)]
    let onSave: (BandAlarm) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section("Thời gian") {
                    DatePicker("Giờ báo thức", selection: $selectedDate, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                }

                Section("Thông tin") {
                    TextField("Nhãn báo thức", text: $alarm.label)
                    Toggle("Báo thức thông minh (rung sớm 10 phút)", isOn: $alarm.smartWake)
                }

                Section("Lặp lại") {
                    HStack(spacing: 6) {
                        ForEach(dayLabels, id: \.0) { day, label in
                            let selected = alarm.repeatDays.contains(day)
                            Button {
                                if selected {
                                    alarm.repeatDays.remove(day)
                                } else {
                                    alarm.repeatDays.insert(day)
                                }
                            } label: {
                                Text(label)
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(selected ? Theme.cyan : Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                                    .foregroundStyle(selected ? .black : .white)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .navigationTitle("Chỉnh sửa báo thức")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Hủy") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Lưu") {
                        let comps = Calendar.current.dateComponents([.hour, .minute], from: selectedDate)
                        alarm.hour = comps.hour ?? 7
                        alarm.minute = comps.minute ?? 0
                        onSave(alarm)
                        dismiss()
                    }
                }
            }
            .onAppear {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = alarm.hour
                comps.minute = alarm.minute
                selectedDate = Calendar.current.date(from: comps) ?? Date()
            }
        }
    }
}
