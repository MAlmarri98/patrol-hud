// CustomPIDEditor.swift (WP5). User-defined custom PIDs: list + editor with a Test button.
import SwiftUI
import PIDDecoding
import ELM327
import VehicleState

struct CustomPIDListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @State private var editing: CustomPID?
    @State private var isNew = false

    var body: some View {
        List {
            Section {
                ForEach(model.settings.session.customPIDs) { pid in
                    Button { isNew = false; editing = pid } label: {
                        VStack(alignment: .leading) {
                            Text(pid.name).foregroundStyle(palette.textPrimary)
                            Text("\(pid.header.map { $0 + " " } ?? "")\(pid.command)  \(pid.enabled ? "" : "(disabled)")")
                                .font(HUDTheme.consoleFont).foregroundStyle(palette.textSecondary)
                        }
                    }
                }
                .onDelete { offsets in
                    var s = model.settings
                    s.session.customPIDs.remove(atOffsets: offsets)
                    model.settings = s
                }
                Button { isNew = true; editing = CustomPIDEditor.blank() } label: {
                    Label("Add custom PID", systemImage: "plus.circle").foregroundStyle(palette.accent)
                }
            } footer: {
                HUDListFooter("Nissan-specific values are not standard PIDs. Enter only values from a source you trust.")
            }
            .hudRow()
        }
        .hudList()
        .navigationTitle("Custom PIDs")
        .sheet(item: $editing) { pid in
            NavigationStack {
                CustomPIDEditor(pid: pid) { saved in
                    var s = model.settings
                    if let i = s.session.customPIDs.firstIndex(where: { $0.id == saved.id }) {
                        s.session.customPIDs[i] = saved
                    } else {
                        s.session.customPIDs.append(saved)
                    }
                    model.settings = s
                }
            }
        }
    }
}

struct CustomPIDEditor: View {
    let original: CustomPID
    let onSave: (CustomPID) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.hudPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    @State private var name: String
    @State private var unit: String
    @State private var header: String
    @State private var command: String
    @State private var dataOffset: Int
    @State private var formula: String
    @State private var minText: String
    @State private var maxText: String
    @State private var slow: Bool
    @State private var enabled: Bool
    @State private var testResult: String?

    init(pid: CustomPID, onSave: @escaping (CustomPID) -> Void) {
        self.original = pid
        self.onSave = onSave
        _name = State(initialValue: pid.name)
        _unit = State(initialValue: pid.unit)
        _header = State(initialValue: pid.header ?? "")
        _command = State(initialValue: pid.command)
        _dataOffset = State(initialValue: pid.dataOffset)
        _formula = State(initialValue: pid.formula.text)
        _minText = State(initialValue: String(pid.range.lowerBound))
        _maxText = State(initialValue: String(pid.range.upperBound))
        _slow = State(initialValue: pid.pollClass == .slow)
        _enabled = State(initialValue: pid.enabled)
    }

    static func blank() -> CustomPID {
        CustomPID(name: "", unit: "", command: "", dataOffset: 0,
                  formula: try! FormulaExpression(parsing: "A"),
                  range: 0...100)
    }

    private var parsedFormula: Result<FormulaExpression, FormulaError> {
        do { return .success(try FormulaExpression(parsing: formula)) } catch { return .failure(error) }
    }

    private var commandBytes: [UInt8]? {
        let c = command.filter { !$0.isWhitespace }
        guard c.count >= 2, c.count % 2 == 0 else { return nil }
        var out: [UInt8] = []
        var i = c.startIndex
        while i < c.endIndex {
            let j = c.index(i, offsetBy: 2)
            guard let b = UInt8(c[i..<j], radix: 16) else { return nil }
            out.append(b); i = j
        }
        return out
    }

    private var rangeValues: ClosedRange<Double>? {
        guard let lo = Double(minText), let hi = Double(maxText), lo < hi else { return nil }
        return lo...hi
    }

    private var problem: String? {
        if name.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a name." }
        if commandBytes == nil { return "Command must be hex bytes, e.g. 2101." }
        if case .failure(let e) = parsedFormula { return "Formula: \(describe(e))" }
        if rangeValues == nil { return "Min must be lower than max." }
        return nil
    }

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $name)
                TextField("Unit", text: $unit).autocorrectionDisabled()
                TextField("Header (optional, e.g. 7E1)", text: $header)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                TextField("Request (hex, e.g. 2101)", text: $command)
                    .textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .font(HUDTheme.consoleFont)
                Stepper("Data offset: \(dataOffset)", value: $dataOffset, in: 0...32)
            } header: { HUDListHeader("Definition") }
            .hudRow()
            Section {
                TextField("Formula, e.g. (256*A+B)/10", text: $formula)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(HUDTheme.consoleFont)
                HUDFieldRow("Min") {
                    TextField("Min", text: $minText).keyboardType(.numbersAndPunctuation).monospacedDigit()
                }
                HUDFieldRow("Max") {
                    TextField("Max", text: $maxText).keyboardType(.numbersAndPunctuation).monospacedDigit()
                }
                Toggle("Poll slowly (every few seconds)", isOn: $slow)
                Toggle("Enabled", isOn: $enabled)
            } header: { HUDListHeader("Decoding") } footer: {
                HUDListFooter("A to H are the data bytes after the offset. Supports + - * / and brackets.")
            }
            .hudRow()
            Section {
                Button("Send request and decode") { Task { await test() } }
                    .foregroundStyle(problem == nil ? palette.accent : palette.textSecondary)
                    .disabled(problem != nil)
                if let testResult { Text(testResult).font(HUDTheme.consoleFont).foregroundStyle(palette.textPrimary) }
            } header: { HUDListHeader("Test") }
            .hudRow()
            if let p = problem {
                Section { Label(p, systemImage: "exclamationmark.triangle").foregroundStyle(palette.warn) }
                    .hudRow()
            }
            Section {
            } footer: {
                HUDListFooter("Nissan-specific values are not standard PIDs. Enter only values from a source you trust. Requests that can write to the car are blocked.")
            }
        }
        .hudList()
        .navigationTitle(original.name.isEmpty ? "New custom PID" : "Edit custom PID")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                // Dark text on the accent fill; the system default would be white.
                Button(action: save) {
                    Text("Save").foregroundStyle(problem == nil ? palette.onAccent : palette.textSecondary)
                }
                .buttonStyle(.glassProminent)
                .tint(palette.accent)
                .disabled(problem != nil)
            }
        }
    }

    private func save() {
        guard problem == nil, case .success(let f) = parsedFormula, let r = rangeValues else { return }
        let h = header.trimmingCharacters(in: .whitespaces)
        let cmd = command.filter { !$0.isWhitespace }.uppercased()
        onSave(CustomPID(id: original.id, name: name.trimmingCharacters(in: .whitespaces), unit: unit,
                         header: h.isEmpty ? nil : h.uppercased(), command: cmd, dataOffset: dataOffset,
                         formula: f, range: r, pollClass: slow ? .slow : .verySlow, enabled: enabled))
        dismiss()
    }

    private func test() async {
        guard let cmdBytes = commandBytes, case .success(let f) = parsedFormula else { return }
        testResult = "Sending..."
        do {
            let reply = try await model.sendRaw(command.filter { !$0.isWhitespace })
            let hex = reply.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let bytes = hex.split(separator: " ").compactMap { UInt8($0, radix: 16) }
            let data = Array(bytes.dropFirst(cmdBytes.count + dataOffset))
            if let v = f.evaluate(data) {
                testResult = "Reply: \(hex)\nValue: \((ReadingFormatter.number(v, decimals: 2) ?? ReadingFormatter.placeholder)) \(unit)"
            } else {
                testResult = "Reply: \(hex)\nCould not decode with this formula and offset."
            }
        } catch {
            testResult = RawConsoleView.explain(error)
        }
    }

    private func describe(_ e: FormulaError) -> String {
        switch e {
        case .empty: "empty"
        case .unexpectedCharacter(let c): "unexpected '\(c)'"
        case .unexpectedToken(let t): "unexpected '\(t)'"
        case .unexpectedEnd: "incomplete"
        case .unbalancedParentheses: "brackets do not match"
        case .invalidNumber(let n): "invalid number '\(n)'"
        }
    }
}
