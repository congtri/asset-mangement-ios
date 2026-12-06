import SwiftUI
import UIKit

/// A date control that always shows a compact `dd-MM-yyyy` value instead of
/// the system's long "5 thg 12, 2026" text. Tapping opens a calendar sheet.
struct DateField: View {
    enum Style {
        /// Label on the left, date button on the right (Form rows).
        case formRow
        /// Label above a full-width field (tool cards).
        case stacked
        /// Just the compact date button (inline filters).
        case inline
    }

    let label: String
    @Binding var date: Date
    let language: AppLanguage
    var style: Style = .stacked

    @State private var showPicker = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            switch style {
            case .formRow:
                HStack {
                    Text(label)
                        .foregroundStyle(AppTheme.ink(scheme))
                    Spacer(minLength: 8)
                    button
                }
            case .stacked:
                VStack(alignment: .leading, spacing: 6) {
                    Text(label)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(AppTheme.muted(scheme))
                    button
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .inline:
                button
            }
        }
        .sheet(isPresented: $showPicker) {
            pickerSheet
        }
    }

    private var button: some View {
        Button {
            showPicker = true
        } label: {
            HStack(spacing: 8) {
                Text(DateText.dmy(date))
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink(scheme))
                if style != .inline {
                    Spacer(minLength: 0)
                    Image(systemName: "calendar")
                        .font(.caption)
                        .foregroundStyle(AppTheme.muted(scheme))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, style == .formRow ? 6 : 10)
            .background(AppTheme.surface2(scheme))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(DateText.dmy(date))
    }

    private var pickerSheet: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Text(DateText.dmy(date))
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(AppTheme.ink(scheme))
                    .padding(.top, 16)

                DatePicker("", selection: $date, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: language == .vi ? "vi_VN" : "en_US"))

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppTheme.background(scheme).ignoresSafeArea())
            .navigationTitle(label)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.text("Done", language)) {
                        showPicker = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

extension View {
    /// Keeps swipe-to-dismiss and hides the keyboard when the user taps outside
    /// a text field. No "Done" accessory bar is added.
    func keyboardDismissOnTapOutside() -> some View {
        scrollDismissesKeyboard(.interactively)
            .background(KeyboardDismissInstaller())
    }
}

private struct KeyboardDismissInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        WindowHookView()
    }

    func updateUIView(_ uiView: UIView, context: Context) {}
}

private final class WindowHookView: UIView {
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else { return }
        KeyboardTapDismiss.shared.install(on: window)
    }
}

@MainActor
private final class KeyboardTapDismiss: NSObject, UIGestureRecognizerDelegate {
    static let shared = KeyboardTapDismiss()

    private var installed: [ObjectIdentifier: UITapGestureRecognizer] = [:]

    func install(on window: UIWindow) {
        let identifier = ObjectIdentifier(window)
        guard installed[identifier] == nil else { return }

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        tap.cancelsTouchesInView = false
        tap.delegate = self
        window.addGestureRecognizer(tap)
        installed[identifier] = tap
    }

    @objc private func handleTap() {
        KeyboardDismiss.resign()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldReceive touch: UITouch
    ) -> Bool {
        var view: UIView? = touch.view
        while let current = view {
            if current is UITextInput { return false }
            if current is UIControl { return false }
            view = current.superview
        }
        return true
    }
}

@MainActor
enum KeyboardDismiss {
    static func resign() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}
