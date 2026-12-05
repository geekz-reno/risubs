import RisubsCore
import SwiftUI
import UserNotifications

struct SettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let state: AppState

    @State private var defaultCurrency: String
    @State private var displayCurrency: String
    @State private var reminderTime: Date
    @State private var defaultLeadDays: Set<Int>
    @State private var trialLeadDays: Set<Int>
    @State private var savedEmails: [String]
    @State private var newEmailDraft: String = ""

    init(state: AppState) {
        self.state = state
        let s = state.database.settings
        _defaultCurrency = State(initialValue: CurrencyFormatter.commonCurrencies.contains(s.defaultCurrency) ? s.defaultCurrency : "USD")
        _displayCurrency = State(initialValue: CurrencyFormatter.commonCurrencies.contains(s.displayCurrency) ? s.displayCurrency : "IDR")
        _reminderTime = State(initialValue: state.today.toDate(hour: s.reminderHour, minute: s.reminderMinute) ?? Date())
        _defaultLeadDays = State(initialValue: Set(s.defaultLeadDays))
        _trialLeadDays = State(initialValue: Set(s.trialLeadDays))
        _savedEmails = State(initialValue: s.savedEmails)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Settings")
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            Form {
                Section("Currency") {
                    Picker("Default Currency", selection: $defaultCurrency) {
                        ForEach(CurrencyFormatter.commonCurrencies, id: \.self) { code in
                            Text(code).tag(code)
                        }
                    }

                    Picker("Display Currency", selection: $displayCurrency) {
                        ForEach(CurrencyFormatter.commonCurrencies, id: \.self) { code in
                            Text(code).tag(code)
                        }
                    }
                }

                Section("Saved Accounts") {
                    HStack(spacing: 8) {
                        TextField("Add email or account", text: $newEmailDraft)
                            .onSubmit {
                                addDraftEmail()
                            }
                        Button("Add") {
                            addDraftEmail()
                        }
                        .disabled(newEmailDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    ForEach(savedEmails, id: \.self) { email in
                        HStack {
                            Label(email, systemImage: "at")
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button {
                                savedEmails.removeAll { $0 == email }
                            } label: {
                                Image(systemName: "minus.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("Remove \(email)")
                        }
                    }
                }

                Section("Reminders") {
                    LabeledContent("Notifications") {
                        HStack(spacing: 8) {
                            permissionBadge
                            if state.notificationStatus == .notDetermined {
                                Button("Enable") {
                                    state.requestNotificationsPermission()
                                }
                                .controlSize(.small)
                                .buttonStyle(.borderedProminent)
                            } else if state.notificationStatus == .denied {
                                Button("Open Settings") {
                                    state.notificationManager.openSystemNotificationSettings()
                                }
                                .controlSize(.small)
                                .buttonStyle(.bordered)
                            }
                            Button("Test") {
                                state.sendTestNotification()
                            }
                            .controlSize(.small)
                            .disabled(!state.notificationManager.hasValidBundle)
                        }
                    }

                    DatePicker("Alert Time", selection: $reminderTime, displayedComponents: .hourAndMinute)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Renewals")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        LeadDayPicker(selection: $defaultLeadDays)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Free Trials")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        LeadDayPicker(selection: $trialLeadDays)
                    }

                    let count = state.schedulePlan.notifications.count
                    if state.failedReminderCount > 0 {
                        LabeledContent("\(count) scheduled · \(state.failedReminderCount) failed") {
                            Button("Retry", action: state.scheduleNotificationSync)
                                .controlSize(.small)
                        }
                    } else if let until = state.schedulePlan.coveredUntil, count > 0 {
                        Text("\(count) of \(ReminderPlanner.maxScheduledNotifications) reminder slots queued through \(until.formattedShort()).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Data") {
                    LabeledContent("Folder") {
                        HStack(spacing: 8) {
                            Text(state.store.baseDirectoryURL.path)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Button("Reveal") {
                                state.revealDataFolder()
                            }
                            .controlSize(.small)
                        }
                    }

                    LabeledContent("Backup") {
                        HStack(spacing: 8) {
                            Button("Export…") {
                                state.exportBackup()
                            }
                            .controlSize(.small)

                            Menu("Import…") {
                                Button("Merge with Existing…") {
                                    state.importBackup(mode: .merge)
                                }
                                Button("Replace All…") {
                                    state.importBackup(mode: .replaceAll)
                                }
                            }
                            .controlSize(.small)
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    applyAndClose()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 520, height: 560)
    }

    @ViewBuilder
    private var permissionBadge: some View {
        if !state.notificationManager.hasValidBundle {
            Text("Requires Risubs.app")
                .font(.caption)
                .foregroundStyle(.orange)
        } else {
            switch state.notificationStatus {
            case .authorized, .provisional:
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.green)
            case .denied:
                Label("Denied", systemImage: "xmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
            default:
                Text("Off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func addDraftEmail() {
        let trimmed = newEmailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !savedEmails.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            savedEmails.append(trimmed)
        }
        newEmailDraft = ""
    }

    private func applyAndClose() {
        if !newEmailDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addDraftEmail()
        }
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        let updated = AppSettings(
            defaultCurrency: defaultCurrency,
            displayCurrency: displayCurrency,
            reminderHour: comps.hour ?? 9,
            reminderMinute: comps.minute ?? 0,
            defaultLeadDays: Array(defaultLeadDays).sorted(by: >),
            trialLeadDays: Array(trialLeadDays).sorted(by: >),
            savedEmails: savedEmails
        )
        state.updateSettings(updated)
        dismiss()
    }
}
