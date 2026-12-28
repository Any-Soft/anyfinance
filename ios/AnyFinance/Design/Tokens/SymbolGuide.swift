// SF Symbols guidance, design-spec §9.4.
//
// - Use outlined symbols in toolbars and the tab bar; TabView supplies the filled variant for the
//   selected tab automatically. Use filled variants for completed connection states.
// - Point size follows the bar. Do not set symbol sizes on toolbar or tab items.
// - EVERY toolbar item gets both a title and a symbol: `Label("Sync", systemImage: AFSymbol.sync)`.
//   Vertical bars on iPhone Duo present the icon; an item with a title and no icon is never shown
//   vertically (docs/iphone-duo-notes.md §5).
// - Reserve `ellipsis` for the system overflow menu.

enum AFSymbol {
    static let sync = "arrow.clockwise"
    static let search = "magnifyingglass"
    static let settings = "gearshape"
    static let sidebar = "sidebar.leading"
    /// Menu-bar commands only (`Keyboard/`).
    static let back = "chevron.backward"
    static let nextPage = "arrow.right"
    static let previousPage = "arrow.left"
    static let add = "plus"
    static let export = "square.and.arrow.down"
    static let filter = "line.3.horizontal.decrease.circle"
    static let success = "checkmark.circle.fill"
    static let tag = "tag"
    static let rules = "line.3.horizontal.decrease"
    static let createRule = "text.badge.plus"
    static let split = "arrow.triangle.branch"
    static let overflow = "ellipsis"
    static let more = "ellipsis.circle"
    static let attention = "exclamationmark.circle"
    static let lock = "lock.fill"
    static let pending = "clock"
    static let close = "xmark"
    static let connect = "link"
    static let up = "arrow.up"
    static let down = "arrow.down"
    static let linkArrow = "arrow.up.right"
    static let help = "questionmark.circle"
    static let navigate = "square.grid.2x2"
    static let calendar = "calendar"
    static let dashboard = "square.grid.2x2"
    static let transactions = "list.bullet.rectangle"
    static let transfer = "arrow.left.arrow.right"
    static let accounts = "building.columns"
    static let tags = "tag"
    static let recurring = "repeat"
    static let recurringActive = "repeat.circle.fill"
    static let stopTracking = "repeat.badge.xmark"
    static let expand = "chevron.down"
    static let accountSettings = "slider.horizontal.3"
    static let hide = "eye.slash"
    static let unhide = "eye"
    static let edit = "pencil"
    static let delete = "trash"
    static let reorder = "arrow.up.arrow.down"
    static let newGroup = "folder.badge.plus"
    static let group = "folder"
    /// AI-suggested tag marker and the one-tap confirm.
    static let suggested = "sparkles"
    static let confirm = "checkmark"
    /// Splitwise: a monochrome marker (never the brand green or logo). `splitwise` marks a linked row;
    /// `splitwiseAdd` is the "Add to Splitwise" action.
    static let splitwise = "person.2"
    static let splitwiseAdd = "person.badge.plus"
    static let openExternal = "arrow.up.right.square"
    static let share = "square.and.arrow.up"
    static let remove = "minus.circle"
}
