import MINKCore
import SwiftUI

struct CalendarEventChip: View {
    @Environment(AppModel.self) private var model
    let event: CalendarOccurrence
    var compact = false
    var height: CGFloat? = nil
    @State private var details = false

    private var color: Color { event.color.map(Mink.habit) ?? .secondary }

    var body: some View {
        Button { details = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "calendar").imageScale(.small).foregroundStyle(color).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).lineLimit(1)
                    if !compact {
                        Text(event.allDay ? "All day · " + event.source
                             : event.start.formatted(date: .omitted, time: .shortened) + " · " + event.source)
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .font(.system(size: compact ? 10 : 12, weight: .medium))
            .padding(.horizontal, 5).padding(.vertical, 3)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .topLeading)
            .background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(color.opacity(0.6), style: StrokeStyle(lineWidth: 0.8, dash: [3, 2])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(event.title + " · " + event.source)
        .accessibilityLabel(event.title + ", Apple Calendar, " + event.source)
        .accessibilityValue(event.allDay ? "All day" : event.start.formatted(date: .abbreviated, time: .shortened))
        .contextMenu {
            Button("View Event Details") { details = true }
            Button("Open in Calendar") { model.appleCalendar.open(event) }
        }
        .popover(isPresented: $details) {
            VStack(alignment: .leading, spacing: 8) {
                Text(event.title).font(.headline)
                Label(event.source, systemImage: "calendar")
                if event.allDay {
                    Text("All day")
                    Text(event.start, format: .dateTime.weekday(.wide).month().day())
                } else {
                    Text(event.start, format: .dateTime.weekday(.wide).month().day().hour().minute())
                    Text("Ends " + event.end.formatted(date: .abbreviated, time: .shortened))
                }
                if let location = event.location, !location.isEmpty { Label(location, systemImage: "mappin") }
                if model.linkedCalendarEvents.contains(event.eventID) {
                    Label("Linked from MINK", systemImage: "link")
                }
                Button("Open in Calendar") { model.appleCalendar.open(event) }
            }
            .padding(16)
            .frame(idealWidth: 270)
        }
    }
}

struct TodayCalendarEvents: View {
    @Environment(AppModel.self) private var model
    let scope: AppleCalendar.Scope

    var body: some View {
        let events = model.appleCalendar.events(scope)
        Group {
            if !events.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Apple Calendar").font(.headline).accessibilityAddTraits(.isHeader)
                    ForEach(events) { event in CalendarEventChip(event: event) }
                }
            }
        }
        .task(id: model.today) {
            model.appleCalendar.request(CalendarOccurrence.range(model.today, through: model.today), scope: scope)
        }
        .onDisappear { model.appleCalendar.request(nil, scope: scope) }
    }
}

struct CurrentTimeMarker: View {
    let day: String
    let hourHeight: CGFloat

    var body: some View {
        SwiftUI.TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            if day == Dates.todayKey(now: now) {
                HStack(spacing: 0) {
                    Circle().frame(width: 5, height: 5)
                    Rectangle().frame(height: 1)
                }
                .foregroundStyle(W.danger)
                .offset(y: CGFloat(TaskCalendar.minutes(TaskRules.clock(now))) / 60 * hourHeight - 2)
                .accessibilityLabel("Current time " + now.formatted(date: .omitted, time: .shortened))
            }
        }
        .allowsHitTesting(false)
    }
}
