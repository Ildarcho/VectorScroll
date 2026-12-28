import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: Runtime
    @AppStorage("continueHere") private var continueHere = false
    let expandPreview: () -> Void
    private let installed = Installation.installed(Bundle.main.bundleURL)

    private let existing = Installation.existing
    private var offersReplacement: Bool { !installed && ((existing != nil && !continueHere) || model.installedCopyRunning) }
    private var offersInstallation: Bool { !installed && (offersReplacement || (!continueHere && !model.access)) }

    private var status: String {
        if model.installedCopyRunning { return "Работает копия в «Программах»" }
        if !model.preferences.enabled { return "На паузе" }
        if !model.access { return installed ? "Установлено в «Программы»" : "Доступна пробная прокрутка" }
        if !model.issues.isEmpty { return "Проверьте настройки" }
        return model.running ? "Прокрутка" : "Готово к работе"
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("VectorScroll").font(.system(size: 21, weight: .semibold))
                        Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(status).foregroundStyle(.secondary).font(.callout)
                }
                Spacer()
                if !installed && !offersInstallation && existing != nil {
                    Button("Заменить…") { Installation.install(model: model, replacing: true) }
                } else if !installed && !offersInstallation {
                    Button("Установить…") { Installation.install(model: model) }
                        .help("Установить VectorScroll в папку «Программы»")
                }
                Toggle("Включить", isOn: $model.preferences.enabled)
                    .toggleStyle(.switch).labelsHidden().help("Включить системную прокрутку")
                    .disabled(model.installedCopyRunning)
            }
            setupPanel
            TestPad(settings: model.preferences.motion, opacity: model.preferences.opacity)
                .overlay(alignment: .topTrailing) {
                    Button(action: expandPreview) {
                        Label("Развернуть пробную область", systemImage: "arrow.up.left.and.arrow.down.right")
                            .labelStyle(.iconOnly).font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(.white).frame(width: 30, height: 30)
                            .background(.white.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .help("Развернуть пробную область")
                    .padding(9)
                }
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("Запуск").fontWeight(.semibold)
                    Spacer()
                    Picker("Мышь", selection: $model.preferences.button) {
                        Text("Без мыши").tag(0)
                        ForEach([3, 4, 5], id: \.self) { number in
                            Text("Кнопка \(number)").tag(number)
                        }
                    }.labelsHidden().frame(width: 118)
                    Text("или").foregroundStyle(.secondary)
                    Picker("Клавиши", selection: $model.preferences.shortcut) {
                        ForEach(Shortcut.allCases, id: \.self) { choice in
                            Text(choice.title).tag(choice)
                        }
                    }.labelsHidden().frame(width: 129)
                }
                Text("Чтобы остановить прокрутку, щёлкните мышью или нажмите клавишу.")
                    .foregroundStyle(.secondary).font(.callout)
                Divider().padding(.vertical, 1)
                slider("Скорость", value: $model.preferences.motion.speed, range: 0.25...3, step: 0.05,
                       display: String(format: "%.2f×", model.preferences.motion.speed))
                slider("Мёртвая зона", value: $model.preferences.motion.deadZone, range: 0...40, step: 1,
                       display: "\(Int(model.preferences.motion.deadZone)) пт")
                    .help("Расстояние от точки, в пределах которого страница остаётся неподвижной")
                slider("Ускорение", value: $model.preferences.motion.exponent, range: 1...2.5, step: 0.05,
                       display: String(format: "%.2f", model.preferences.motion.exponent))
                    .help("Чем выше значение, тем мягче старт и сильнее ускорение вдали от точки")
                slider("Непрозрачность", value: $model.preferences.opacity, range: 0.1...1, step: 0.05,
                       display: "\(Int((model.preferences.opacity * 100).rounded())) %")
                    .help("Непрозрачность метки. Чем ниже, тем меньше она закрывает текст.")
                Divider().padding(.vertical, 1)
                HStack {
                    Toggle("По горизонтали", isOn: $model.preferences.motion.horizontal)
                    Spacer()
                    Text("Инверсия").foregroundStyle(.secondary)
                    Toggle("X", isOn: $model.preferences.motion.reverseX)
                        .disabled(!model.preferences.motion.horizontal)
                    Toggle("Y", isOn: $model.preferences.motion.reverseY)
                }.toggleStyle(.checkbox)
            }
            .padding(16).background(.background.opacity(0.70), in: RoundedRectangle(cornerRadius: 13))
            .disabled(model.installedCopyRunning)
            HStack {
                Button("По умолчанию") {
                    let enabled = model.preferences.enabled
                    var defaults = Preferences()
                    defaults.enabled = enabled
                    model.preferences = defaults
                }
                .disabled(model.installedCopyRunning)
                Spacer()
                if model.preferences.enabled {
                    if model.preferences.button != 0 {
                        connection("Мышь", model.mouseReady)
                    }
                    if model.preferences.shortcut != .none {
                        connection("Клавиши", model.shortcutReady)
                    }
                }
                Button("Готово") { NSApp.keyWindow?.close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 20)
        .frame(width: 526).fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .disabled(model.relaunching)
    }

    private func connection(_ title: String, _ ready: Bool) -> some View {
        HStack(spacing: 4) {
            Circle().fill(ready ? Color.green : Color.secondary).frame(width: 7, height: 7)
            Text(title)
        }.font(.callout).foregroundStyle(.secondary)
            .help(ready ? "Подключено" : "Не подключено")
    }

    private var setupPanel: some View {
        VStack(alignment: .leading, spacing: 9) {
            if offersReplacement {
                Label("VectorScroll уже установлен", systemImage: "arrow.triangle.2.circlepath")
                    .fontWeight(.semibold)
                Text("Проверьте версии и подтвердите замену в «Программах». Предыдущая версия сохранится.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Заменить…") { Installation.install(model: model, replacing: true) }
                        .buttonStyle(.borderedProminent)
                    Button("Установить отдельно…") { Installation.install(model: model) }
                    if !model.installedCopyRunning {
                        Button("Продолжить здесь") { continueHere = true }
                    }
                }
            } else if model.installedCopyRunning {
                Label("Прокруткой управляет другая копия VectorScroll", systemImage: "info.circle")
                    .fontWeight(.semibold)
                Text("Закройте её через меню «Завершить VectorScroll». Эта копия подключится автоматически.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if offersInstallation {
                Label("Установите VectorScroll в «Программы»", systemImage: "folder")
                    .fontWeight(.semibold)
                Text("После установки приложение откроется из «Программ». Там можно будет разрешить прокрутку в других приложениях.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Установить…") { Installation.install(model: model) }
                        .buttonStyle(.borderedProminent)
                    Button("Продолжить здесь") { continueHere = true }
                        .help("Использовать текущую копию без установки")
                }
            } else {
                HStack(spacing: 8) {
                    statusIcon.frame(width: 17)
                    Text(checkTitle).fontWeight(.semibold)
                    Spacer()
                    Button("Проверить") {
                        Task { await model.checkConnection() }
                    }
                    .disabled(model.checkState == .checking)
                    .help("Проверить доступ и заново подключить выбранные способы запуска")
                }
                if !model.access {
                    Text(accessHint)
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        if !model.requested {
                            Button("Запросить доступ…") { model.requestAccess() }
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Настройки доступа…") { openSystemSettings() }
                            .help("Открыть раздел «\(accessPane)» в настройках macOS")
                        if model.requested || model.checkState != .idle {
                            Button("Перезапустить") { Installation.relaunch(model: model) }
                        }
                    }
                    .disabled(model.checkState == .checking)
                }
                if !model.issues.isEmpty {
                    Text(model.issues.joined(separator: " ")).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(.tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 13))
    }

    @ViewBuilder private var statusIcon: some View {
        switch model.setupStatus {
        case .checking:
            ProgressView().controlSize(.small)
        case .needsAccess:
            Image(systemName: "hand.raised").foregroundStyle(.tint)
        case .paused:
            Image(systemName: "pause.circle.fill").foregroundStyle(.secondary)
        case .denied, .needsTrigger:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        case .ready:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }

    private var checkTitle: String {
        switch model.setupStatus {
        case .checking: "Проверяем подключение…"
        case .needsAccess: "Прокрутка в других приложениях"
        case .denied: "macOS пока не подтвердила доступ"
        case .paused: "Доступ есть. Прокрутка на паузе"
        case .needsTrigger: "Доступ есть. Проверьте способ запуска"
        case .ready: model.checkState == .finished ? "Проверено. Прокрутка подключена" : "Прокрутка подключена"
        }
    }

    private var accessPane: String {
        if #available(macOS 27, *) {
            return "Обход защиты системы и приложений"
        } else {
            return "Универсальный доступ"
        }
    }

    private var accessHint: String {
        if model.requested || model.checkState != .idle {
            return "В разделе «\(accessPane)» включите VectorScroll. Если доступ уже включён, перезапустите приложение."
        }
        return "Чтобы прокручивать страницы в других приложениях, нужен доступ к отправке событий ввода. Пробная область работает без него."
    }

    private func openSystemSettings() {
        // Settings anchors can change between macOS releases. Keep a manual route visible.
        let workspace = NSWorkspace.shared
        let security = "x-apple.systempreferences:com.apple.preference.security"
        for path in [security + "?Privacy_Accessibility", security + "?Privacy"] {
            if let url = URL(string: path), workspace.open(url) { return }
        }
        guard let url = workspace.urlForApplication(withBundleIdentifier: "com.apple.systempreferences"),
              workspace.open(url) else {
            let alert = NSAlert()
            alert.messageText = "Не удалось открыть «Системные настройки»"
            alert.informativeText = "Откройте «Системные настройки» → «Конфиденциальность и безопасность» → «\(accessPane)»."
            alert.runModal()
            return
        }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>,
                        step: Double, display: String) -> some View {
        HStack(spacing: 12) {
            Text(label).frame(width: 112, alignment: .leading)
            Slider(value: Binding(get: { value.wrappedValue }, set: {
                value.wrappedValue = min(range.upperBound, max(range.lowerBound, ($0 / step).rounded() * step))
            }), in: range) { Text(label) }.labelsHidden()
            Text(display).monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
        }
    }
}
