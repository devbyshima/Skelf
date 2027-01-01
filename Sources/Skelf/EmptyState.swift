// The empty states: an isometric picture with a title and one line under it, in the middle of the
// space they have. The grid shows them over the collection view and the menu-bar popover in place of
// its rows, whenever there is nothing to list: a search with no matches, an empty Favorites or
// folder, or a fresh install with no skills yet.

import SwiftUI

/// What a screen is empty *of* — picks the picture, title, and guidance copy.
enum EmptyKind: Equatable {
    case searchNoResults(String)   // a global search matched nothing
    case searching(String)         // on-device AI is still ranking — don't flash "no results"
    case noFavorites               // the Favorites screen, with nothing favorited
    case emptyFolder               // a folder with no skills or sub-folders
    case noSkills                  // no skills installed anywhere (first run)
    case nothingInMenuBar          // the popover, with no favorites and no folder added to it

    var scene: EmptyScene {
        switch self {
        case .searchNoResults: .noResults
        case .searching: .searching
        case .noFavorites, .nothingInMenuBar: .favorites
        case .emptyFolder: .folder
        case .noSkills: .noSkills
        }
    }
    var title: String {
        switch self {
        case .searchNoResults(let query): "No Results for “\(query)”"
        case .searching: "Searching…"
        case .noFavorites, .nothingInMenuBar: "No Favorites Yet"
        case .emptyFolder: "Empty Folder"
        case .noSkills: "No Skills Installed"
        }
    }
    /// One short line, never two.
    var message: String {
        switch self {
        case .searchNoResults: "Try other words."
        case .searching: "Looking through your skills."
        case .noFavorites, .nothingInMenuBar: "Star a skill to keep it here."
        case .emptyFolder: "Move a skill here from its ⋯ menu."
        case .noSkills: "Skills you install show up here."
        }
    }
}

/// A picture, a title and a line. `compact` is for the menu-bar popover.
struct EmptyState: View {
    let kind: EmptyKind
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 10 : 18) {
            Isometric(scene: kind.scene, width: compact ? 180 : 320)
            VStack(spacing: compact ? 3 : 6) {
                Text(kind.title)
                    .font(compact ? .skelf(14, .bold) : .skelf(21, .bold))
                    .foregroundStyle(Color.ink)
                    .lineLimit(2)
                Text(kind.message)
                    .font(compact ? .skelf(12) : .skelf(14))
                    .foregroundStyle(Color.quiet)
                    .lineLimit(1)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: compact ? 236 : 360)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Renders the grid's empty state for `kind`, or nothing when `kind` is nil (the grid has content).
struct GridEmptyState: View {
    let kind: EmptyKind?

    var body: some View {
        if let kind { EmptyState(kind: kind).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity) }
    }
}
