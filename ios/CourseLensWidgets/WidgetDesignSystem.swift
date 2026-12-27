import SwiftUI
import WidgetKit

// MARK: - Deep Link URLs

enum CourseLensDeepLinks {
  static let schedule = URL(string: "courselens://open?tab=schedule")!
  static let exams = URL(string: "courselens://open?tab=exams")!
  static let grab = URL(string: "courselens://open?tab=grab")!
}

// MARK: - CourseLens 8-Color Deterministic Palette & Exam Urgency Colors

enum CourseLensWidgetPalette {
  /// Matches the 8-color muted mineral `CourseLensTheme.coursePalette[0..7]` in `lib/ui/core/theme.dart`
  /// and `GlanceSnapshotBuilder.courseColorIndex`.
  static let courseAccents: [Color] = [
    Color(red: 0.231, green: 0.373, blue: 0.620), // 0: Slate Cobalt    (#3B5F9E)
    Color(red: 0.239, green: 0.478, blue: 0.384), // 1: Sage Moss       (#3D7A62)
    Color(red: 0.659, green: 0.365, blue: 0.263), // 2: Warm Terracotta (#A85D43)
    Color(red: 0.459, green: 0.341, blue: 0.545), // 3: Dusk Plum       (#75578B)
    Color(red: 0.608, green: 0.455, blue: 0.180), // 4: Ochre Sand      (#9B742E)
    Color(red: 0.184, green: 0.455, blue: 0.510), // 5: Fjord Teal      (#2F7482)
    Color(red: 0.620, green: 0.310, blue: 0.380), // 6: Camellia Rose   (#9E4F61)
    Color(red: 0.302, green: 0.349, blue: 0.600), // 7: Indigo Ink      (#4D5999)
  ]

  static let darkModeCourseAccents: [Color] = [
    Color(red: 0.498, green: 0.643, blue: 0.878), // 0: Slate Cobalt    (#7FA4E0)
    Color(red: 0.467, green: 0.710, blue: 0.612), // 1: Sage Moss       (#77B59C)
    Color(red: 0.839, green: 0.569, blue: 0.471), // 2: Warm Terracotta (#D69178)
    Color(red: 0.686, green: 0.573, blue: 0.780), // 3: Dusk Plum       (#AF92C7)
    Color(red: 0.812, green: 0.663, blue: 0.384), // 4: Ochre Sand      (#CFA962)
    Color(red: 0.431, green: 0.702, blue: 0.761), // 5: Fjord Teal      (#6EB3C2)
    Color(red: 0.831, green: 0.533, blue: 0.600), // 6: Camellia Rose   (#D48899)
    Color(red: 0.549, green: 0.592, blue: 0.839), // 7: Indigo Ink      (#8C97D6)
  ]

  static func courseAccent(for index: Int, colorScheme: ColorScheme) -> Color {
    let list = colorScheme == .dark ? darkModeCourseAccents : courseAccents
    let safeIndex = ((index % list.count) + list.count) % list.count
    return list[safeIndex]
  }

  static func examUrgencyColor(daysLeft: Int, colorScheme: ColorScheme) -> Color {
    if daysLeft <= 3 {
      return colorScheme == .dark
        ? Color(red: 0.910, green: 0.420, blue: 0.420) // Cinnabar Dark  (#E86B6B)
        : Color(red: 0.769, green: 0.227, blue: 0.227) // Cinnabar Light (#C43A3A)
    } else if daysLeft <= 14 {
      return colorScheme == .dark
        ? Color(red: 0.886, green: 0.627, blue: 0.278) // Ochre Dark     (#E2A047)
        : Color(red: 0.710, green: 0.420, blue: 0.078) // Ochre Light    (#B56B14)
    } else {
      return colorScheme == .dark
        ? Color(red: 0.431, green: 0.584, blue: 0.961) // Optical Cobalt Dark (#6E95F5)
        : Color(red: 0.173, green: 0.322, blue: 0.710) // Optical Cobalt Light (#2C52B5)
    }
  }

  static let brandAccent = Color(red: 0.173, green: 0.322, blue: 0.710) // #2C52B5
  static let grabAmber = Color(red: 0.710, green: 0.420, blue: 0.078) // #B56B14
}

// MARK: - iOS 16 / 17+ / 18+ / 26 Widget Container & Tinting Compatibility

extension View {
  /// Applies iOS 17+ `.containerBackground(.fill.tertiary, for: .widget)` for Home Screen
  /// widgets (and `.clear` for Lock Screen accessory widgets) while keeping iOS 16.2 clean.
  @ViewBuilder
  func courseLensWidgetSurface(isAccessory: Bool = false) -> some View {
    if #available(iOS 17.0, *) {
      if isAccessory {
        self.containerBackground(.clear, for: .widget)
      } else {
        self.containerBackground(.fill.tertiary, for: .widget)
      }
    } else {
      if isAccessory {
        self
      } else {
        self
          .padding(14)
          .background(Color(uiColor: .secondarySystemGroupedBackground))
      }
    }
  }
}

// MARK: - Shared Reusable Micro-Components

struct WidgetStatusPill: View {
  let text: String
  let accent: Color
  var icon: String? = nil

  @Environment(\.colorScheme) private var colorScheme
  @Environment(\.widgetRenderingMode) private var renderingMode

  var body: some View {
    HStack(spacing: 3) {
      if let icon {
        Image(systemName: icon)
          .font(.system(size: 8.5, weight: .bold))
      }
      Text(text)
        .font(.system(size: 10, weight: .semibold))
        .lineLimit(1)
    }
    .foregroundColor(renderingMode == .fullColor ? accent : .primary)
    .padding(.horizontal, 6)
    .padding(.vertical, 2)
    .background(
      Capsule()
        .fill(
          renderingMode == .fullColor
            ? accent.opacity(colorScheme == .dark ? 0.22 : 0.13)
            : Color.primary.opacity(0.14)
        )
    )
    .widgetAccentable()
  }
}

struct WidgetEmptyStateView: View {
  let icon: String
  let title: String
  let subtitle: String
  var compact: Bool = false

  var body: some View {
    VStack(spacing: compact ? 5 : 7) {
      Image(systemName: icon)
        .font(.system(size: compact ? 22 : 26, weight: .light))
        .foregroundStyle(.secondary)
        .widgetAccentable()

      Text(title)
        .font(.system(size: compact ? 13 : 14, weight: .semibold))
        .foregroundStyle(.primary)
        .lineLimit(1)

      Text(subtitle)
        .font(.system(size: compact ? 10.5 : 11.5))
        .foregroundStyle(.secondary)
        .multilineTextAlignment(.center)
        .lineLimit(2)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
