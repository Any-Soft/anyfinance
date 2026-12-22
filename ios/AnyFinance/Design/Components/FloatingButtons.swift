import SwiftUI

/// Round floating buttons for the compact chrome: navigation (bottom-left) and + (bottom-right).
/// Icon-only visually, with a real title for VoiceOver. `.prominent` is the filled primary action.
struct FloatingCircleLabel: View {
    enum Emphasis: Hashable {
        case standard
        case prominent
    }

    let title: String
    let systemImage: String
    var emphasis: Emphasis = .standard

    var body: some View {
        Label(title, systemImage: systemImage)
            .labelStyle(.iconOnly)
            .font(.title3.weight(.semibold))
            .foregroundStyle(emphasis == .prominent ? AFColor.inkInverse : AFColor.inkPrimary)
            .frame(width: AFSpace.floatingButton, height: AFSpace.floatingButton)
            .background(emphasis == .prominent ? AFColor.bgInverse : AFColor.bgElevated, in: Circle())
            .overlay { Circle().strokeBorder(AFColor.lineStrong, lineWidth: emphasis == .prominent ? 0 : 0.5) }
            .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 4)
            .contentShape(Circle())
    }
}

struct FloatingCircleButton: View {
    let title: String
    let systemImage: String
    var emphasis: FloatingCircleLabel.Emphasis = .standard
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            FloatingCircleLabel(title: title, systemImage: systemImage, emphasis: emphasis)
        }
        .buttonStyle(.plain)
    }
}

struct FloatingCircleMenu<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: Content

    var body: some View {
        Menu {
            content
        } label: {
            FloatingCircleLabel(title: title, systemImage: systemImage)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
    }
}

#Preview("Floating buttons") {
    HStack {
        FloatingCircleMenu(title: "Go to", systemImage: AFSymbol.navigate) {
            Button("Dashboard") {}
        }
        Spacer()
        FloatingCircleButton(title: "Add", systemImage: AFSymbol.add, emphasis: .prominent) {}
    }
    .padding()
}
