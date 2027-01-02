import SwiftUI

struct RecurringCalendar: View {
    @Environment(RecurringViewModel.self) private var model
    let month: RecurringMonth

    var body: some View {
        VStack(spacing: AFSpace.s4) {
            Button {
                model.showCalendar = false
            } label: {
                HStack(spacing: AFSpace.s8) {
                    Text("Calendar").font(AFFont.headline)
                    Image(systemName: "chevron.up").font(AFFont.caption)
                    Spacer(minLength: 0)
                    marker(paid: true)
                    Text("Paid").foregroundStyle(AFColor.inkDetail)
                    marker(paid: false)
                    Text("Upcoming").foregroundStyle(AFColor.inkDetail)
                }
                .font(AFFont.caption)
                .frame(minHeight: AFSpace.tagListRowHeight)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Hide calendar")
            .accessibilityIdentifier("hide-recurring-calendar")
            // Eager rows: a lazy grid inside the List's single self-sizing row keeps invalidating layout while idle.
            VStack(spacing: AFSpace.s4) {
                HStack(spacing: 0) {
                    ForEach(month.weekdays.indices, id: \.self) { index in
                        Text(month.weekdays[index]).font(AFFont.caption)
                            .foregroundStyle(AFColor.inkDetail).lineLimit(1)
                            .accessibilityHidden(true)
                            .frame(minWidth: 0, maxWidth: .infinity)
                    }
                }
                ForEach(month.weeks) { week in
                    HStack(spacing: 0) {
                        ForEach(week.days) { day in
                            // Outside the cell's accessibility element, so its VoiceOver frame stays the content's.
                            cell(day).frame(minWidth: 0, maxWidth: .infinity)
                        }
                    }
                }
            }
            // Rows keep their ideal height, so the blank days' clear color cannot stretch them.
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func cell(_ day: RecurringMonth.Day) -> some View {
        if let date = day.date {
            VStack(spacing: 0) {
                Text(day.label)
                    .font(day.hasPaid || day.hasUpcoming || day.isToday ? AFFont.subhead : .subheadline)
                    .foregroundStyle(day.isToday ? AFColor.inkInverse : AFColor.inkPrimary)
                    .frame(minWidth: AFSpace.timeframeChipHeight, minHeight: AFSpace.timeframeChipHeight)
                    .background(day.isToday ? AFColor.inkPrimary : .clear, in: Circle())
                HStack(spacing: AFSpace.s4) {
                    if day.hasPaid { marker(paid: true) }
                    if day.hasUpcoming { marker(paid: false) }
                }
                .frame(height: AFSpace.s4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
            .accessibilityValue([day.isToday ? "Today" : nil, day.hasPaid ? "Paid" : nil,
                                 day.hasUpcoming ? "Upcoming" : nil].compactMap { $0 }.joined(separator: ", "))
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    private func marker(paid: Bool) -> some View {
        Circle()
            .fill(paid ? Color.clear : AFColor.inkPrimary)
            .overlay { if paid { Circle().strokeBorder(AFColor.inkDetail) } }
            .frame(width: AFSpace.s4, height: AFSpace.s4)
            .accessibilityHidden(true)
    }
}
