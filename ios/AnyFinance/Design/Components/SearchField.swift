import SwiftUI

/// Rounded search field with an optional trailing control (the filter icon in compact chrome).
/// `.standard` sits on the canvas (`bg.inset`); `.sidebar` is the dark sidebar's field.
struct SearchField<Trailing: View>: View {
    enum Style: Hashable {
        case standard
        case sidebar
    }

    @Binding var text: String
    var prompt: String
    var style: Style
    var onSubmit: (() -> Void)?
    private let trailing: Trailing

    init(
        text: Binding<String>, prompt: String = "Search", style: Style = .standard,
        onSubmit: (() -> Void)? = nil, @ViewBuilder trailing: () -> Trailing
    ) {
        _text = text
        self.prompt = prompt
        self.style = style
        self.onSubmit = onSubmit
        self.trailing = trailing()
    }

    private var ink: Color { style == .sidebar ? AFColor.sidebarInk : AFColor.inkPrimary }
    private var secondary: Color { style == .sidebar ? AFColor.sidebarInkSecondary : AFColor.inkSecondary }
    private var fill: Color { style == .sidebar ? AFColor.sidebarField : AFColor.bgInset }

    var body: some View {
        HStack(spacing: AFSpace.s8) {
            Image(systemName: AFSymbol.search)
                .foregroundStyle(secondary)
                .accessibilityHidden(true)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(secondary))
                .accessibilityLabel(prompt)
                .font(AFFont.body)
                .foregroundStyle(ink)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { onSubmit?() }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Label("Clear", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(secondary)
                }
                .buttonStyle(.plain)
            }
            trailing
        }
        .padding(.leading, AFSpace.s12)
        .padding(.trailing, AFSpace.s8)
        .frame(minHeight: AFSpace.searchFieldHeight)
        .background(fill, in: Capsule())
    }
}

extension SearchField where Trailing == EmptyView {
    init(text: Binding<String>, prompt: String = "Search", style: Style = .standard, onSubmit: (() -> Void)? = nil) {
        self.init(text: text, prompt: prompt, style: style, onSubmit: onSubmit) { EmptyView() }
    }
}

#Preview("Search fields") {
    @Previewable @State var text = ""
    VStack(spacing: AFSpace.s16) {
        SearchField(text: $text, prompt: "Search transactions") {
            Button {} label: {
                Label("Filter", systemImage: AFSymbol.filter).labelStyle(.iconOnly)
            }
        }
        SearchField(text: $text, style: .sidebar)
            .padding()
            .background(AFColor.sidebarBg)
    }
    .padding()
}
