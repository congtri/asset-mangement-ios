import SwiftUI

extension Binding where Value == String {
    /// Returns a text binding that formats grouping separators on every edit.
    func groupedNumber(allowsDecimal: Bool, maxFractionDigits: Int = 2) -> Binding<String> {
        Binding(
            get: {
                allowsDecimal
                    ? NumberInputFormatter.groupedDecimal(wrappedValue, maxFractionDigits: maxFractionDigits)
                    : NumberInputFormatter.groupedInteger(wrappedValue)
            },
            set: { newValue in
                wrappedValue = allowsDecimal
                    ? NumberInputFormatter.groupedDecimal(newValue, maxFractionDigits: maxFractionDigits)
                    : NumberInputFormatter.groupedInteger(newValue)
            }
        )
    }
}
