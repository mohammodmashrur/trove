import SwiftUI

/// The entries of Home's left sidebar, in the order they're listed. The first one is where tvOS parks focus
/// when nothing else on screen can take it.
enum RailItem: String, CaseIterable, Identifiable {
    case profile = "Profile", search = "Search", home = "Home", movies = "Movies", shows = "TV Shows", library = "Library", settings = "Settings"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .profile: "person.crop.circle"
        case .search: "magnifyingglass"
        case .home: "house.fill"
        case .movies: "film.stack"
        case .shows: "tv"
        case .library: "square.stack"
        case .settings: "gearshape.fill"
        }
    }
    /// A wider gap separates the profile above, the places to browse, and settings below.
    var gapBefore: CGFloat { self == .search || self == .settings ? 34 : 0 }
}

/// One sidebar row. Focused, the icon lifts into its own disc and its title appears beside it; both settle back
/// when focus moves on. A small accent bar marks which section of Home you're in.
struct RailRow: View {
    let item: RailItem
    let focused: Bool
    let current: Bool
    let accent: Color
    let profile: ProfileStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let iconSize: CGFloat = 42
    private static let discSize: CGFloat = 72

    var body: some View {
        icon(focused ? Theme.pitch : Theme.bone)
            .background {
                Circle().fill(Theme.bone).frame(width: Self.discSize, height: Self.discSize)
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
                    .scaleEffect(focused ? 1 : 0.4)
                    .opacity(focused ? 1 : 0)
            }
            .scaleEffect(focused ? 1.12 : 1)
            .opacity(focused || current || item == .profile ? 1 : 0.65)
            .frame(maxWidth: .infinity)
            .frame(height: 60)
            .overlay(alignment: .bottom) {
                if current, !focused { Capsule().fill(accent).frame(width: 22, height: 4).offset(y: 4) }
            }
            // The title floats over the page, so nothing has to move aside for it.
            .overlay(alignment: .leading) {
                if focused {
                    title.transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(x: -18)))
                }
            }
            .animation(.spring(response: 0.34, dampingFraction: 0.62), value: focused)
    }

    private var title: some View {
        Text(label).font(Theme.Font.display(32)).tracking(-0.3).foregroundStyle(Theme.bone).lineLimit(1).fixedSize()
            .padding(.horizontal, 28)
            .frame(height: 64)
            // Opaque, not a shade: the words read the same whatever colour, artwork or text sits underneath.
            .background(Capsule().fill(Theme.pitch))
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1.5))
            .shadow(color: .black.opacity(0.6), radius: 20, y: 10)
            .offset(x: 84)
    }

    private var label: String {
        item == .profile && !profile.displayName.isEmpty ? profile.displayName : item.rawValue
    }

    @ViewBuilder private func icon(_ tint: Color) -> some View {
        if item == .profile {
            AvatarView(profile: profile).frame(width: Self.iconSize, height: Self.iconSize)
        } else {
            Image(systemName: item.icon).font(.system(size: 28, weight: .semibold)).foregroundStyle(tint)
                .frame(width: Self.iconSize, height: Self.iconSize)
        }
    }
}
