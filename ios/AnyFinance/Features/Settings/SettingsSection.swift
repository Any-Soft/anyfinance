import SwiftUI

/// Flat sections share the rows' gutter. Header/footer rows avoid the extra native header inset
/// and the rounded clipping mask that inset-grouped lists apply to their first and last rows.
struct SettingsSection<Content: View, Header: View, Footer: View>: View {
    let content: Content
    let header: Header
    let footer: Footer

    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header, @ViewBuilder footer: () -> Footer) {
        self.content = content()
        self.header = header()
        self.footer = footer()
    }

    var body: some View {
        Section {
            if Header.self != EmptyView.self {
                header
                    .padding(.top, AFSpace.s8)
                    .padding(.bottom, AFSpace.s4)
                    .afSettingsContentRow()
            }
            content
            if Footer.self != EmptyView.self {
                footer
                    .font(AFFont.footnote)
                    .foregroundStyle(AFColor.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, AFSpace.s4)
                    .padding(.bottom, AFSpace.s8)
                    .afSettingsContentRow()
            }
        }
        .listSectionSeparator(.hidden)
    }
}

extension SettingsSection where Footer == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> Header) {
        self.init(content: content, header: header, footer: { EmptyView() })
    }
}

extension SettingsSection where Header == EmptyView {
    init(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.init(content: content, header: { EmptyView() }, footer: footer)
    }
}

extension SettingsSection where Header == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) {
        self.init(content: content, header: { EmptyView() }, footer: { EmptyView() })
    }
}
