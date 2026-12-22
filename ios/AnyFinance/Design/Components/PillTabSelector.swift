import SwiftUI

/// Horizontally scrolling pill tabs: the compact (outer display) chrome's destination selector, under the title.
/// The selected pill is filled (`bg.inverse`), the others sit in `bg.inset`. Generic over the value so it carries no
/// navigation knowledge; the shell passes destinations and a title closure.
struct PillTabSelector<Value: Hashable>: View {
    let items: [Value]
    @Binding var selection: Value
    let title: (Value) -> String

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: AFSpace.s8) {
                    ForEach(items, id: \.self) { item in
                        let isSelected = item == selection
                        Button {
                            selection = item
                        } label: {
                            Text(title(item))
                                .font(AFFont.callout.weight(.semibold))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(isSelected ? AFColor.inkInverse : AFColor.inkPrimary)
                                .padding(.horizontal, AFSpace.s16)
                                .frame(minHeight: 36)
                                .background(isSelected ? AFColor.bgInverse : AFColor.bgInset, in: Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(item)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                // Layout margin per edge (asymmetric safe areas); the pills scroll under it.
                .scenePadding(.horizontal)
            }
            .onChange(of: selection) { _, new in
                withAnimation { proxy.scrollTo(new, anchor: .center) }
            }
        }
    }
}

#Preview("Pill tabs") {
    @Previewable @State var selection = Destination.transactions
    PillTabSelector(items: Destination.allCases, selection: $selection) { $0.title }
}
