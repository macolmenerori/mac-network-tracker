import AppKit
import SwiftUI
import TrackerCore

/// The apps, highest total first.
///
/// This view and `AppRow` read only the order of the list. The numbers are read by the rows'
/// labels, so that new numbers do not make SwiftUI compare the whole list.
struct UsageList: View {
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Bindable var model: MainPageModel
  let settings: AppSettings
  let icons: AppIconProvider

  var body: some View {
    List(selection: $model.selection) {
      ForEach(model.entries) { entry in
        AppRow(model: model, entry: entry, settings: settings, icons: icons)
          .tag(MainPageModel.RowID.app(entry.id))
      }
    }
    .listStyle(.inset)
    .animation(reduceMotion ? nil : .default, value: model.entries)
    // The way to react to a double-click without breaking selection. The menu stays empty.
    .contextMenu(forSelectionType: MainPageModel.RowID.self) { _ in
    } primaryAction: { rows in
      for row in rows { model.toggle(row) }
    }
  }
}

/// An app, with its processes below it when there are several.
private struct AppRow: View {
  let model: MainPageModel
  let entry: MainPageModel.AppEntry
  let settings: AppSettings
  let icons: AppIconProvider

  var body: some View {
    if entry.processIDs.isEmpty {
      label
    } else {
      DisclosureGroup(isExpanded: isExpanded) {
        ForEach(entry.processIDs, id: \.self) { id in
          ProcessLabel(model: model, id: id, settings: settings)
            .tag(MainPageModel.RowID.process(id))
        }
      } label: {
        label
      }
    }
  }

  private var label: some View {
    AppLabel(model: model, id: entry.id, settings: settings, icons: icons)
  }

  private var isExpanded: Binding<Bool> {
    Binding {
      model.isExpanded(entry.id)
    } set: {
      model.setExpanded($0, entry.id)
    }
  }
}

// The labels put their condition inside a stack on purpose. A bare `if` is part of the list's
// structure, and the list would be compared again for every new number.

private struct AppLabel: View {
  let model: MainPageModel
  let id: String
  let settings: AppSettings
  let icons: AppIconProvider

  var body: some View {
    HStack {
      if let app = model.app(id) {
        UsageRow(
          model: model, name: app.name, bytes: app.bytes,
          speed: settings.showsLiveSpeed ? app.speed : nil,
          icon: icons.icon(forAppPath: app.appPath))
      }
    }
  }
}

private struct ProcessLabel: View {
  let model: MainPageModel
  let id: String
  let settings: AppSettings

  var body: some View {
    HStack {
      if let usage = model.process(id) {
        UsageRow(
          model: model, name: usage.process.processName, bytes: usage.bytes,
          speed: settings.showsLiveSpeed ? usage.speed : nil)
      }
    }
  }
}
