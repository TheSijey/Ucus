import SwiftUI

/// Tarih/saat satırı. Dokununca altında çarklı seçici açılır, "Tamam" ile kapanır.
/// Apple'ın açılır seçicisi boş bir yere dokunarak kapatılıyordu; yanlışlıkla başka yere basılabiliyordu.
struct DateRow: View {
    let title: String
    @Binding var selection: Date
    var range: ClosedRange<Date> = Date.distantPast...Date.distantFuture
    var components: DatePickerComponents = [.date, .hourAndMinute]
    @State private var open = false

    init(_ title: String, selection: Binding<Date>, in range: ClosedRange<Date> = Date.distantPast...Date.distantFuture,
         displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {
        self.title = title
        _selection = selection
        self.range = range
        components = displayedComponents
    }

    init(_ title: String, selection: Binding<Date>, in range: PartialRangeThrough<Date>,
         displayedComponents: DatePickerComponents = [.date, .hourAndMinute]) {
        self.init(title, selection: selection, in: Date.distantPast...range.upperBound, displayedComponents: displayedComponents)
    }

    private var valueText: String {
        let hasDate = components.contains(.date)
        let hasTime = components.contains(.hourAndMinute)
        if hasDate && hasTime { return "\(Fmt.day(selection)), \(Fmt.time(selection))" }
        if hasDate { return Fmt.date(selection) }
        return Fmt.time(selection)
    }

    var body: some View {
        VStack(spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
            } label: {
                HStack {
                    Text(title)
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text(valueText)
                        .font(.body.weight(.semibold).monospacedDigit())
                        .foregroundStyle(open ? Theme.primary : Theme.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.primary.opacity(open ? 0.15 : 0.08), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityValue(valueText)
            .accessibilityHint(open ? "Seçiciyi kapatır" : "Seçiciyi açar")

            if open {
                DatePicker(title, selection: $selection, in: range, displayedComponents: components)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(maxWidth: .infinity)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { open = false }
                } label: {
                    Text("Tamam")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
    }
}
