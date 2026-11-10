#if canImport(SwiftUI)
import SwiftUI

/// The "Do Not Sell or Share My Personal Information" switch (CCPA opt-out), bound to
/// `GMPrivacy.doNotSell`. Drop it into any Settings list and pass the app's accent as
/// `tint`. Apps with their own row design bind to `DoNotSellViewModel` instead.
public struct DoNotSellToggleRow: View {
    public static let defaultTitle = "Do Not Sell or Share My Personal Information"
    public static let defaultCaption = "The app works the same either way."

    private enum Layout {
        static let textSpacing: CGFloat = 4
    }

    private let title: String
    private let caption: String?
    private let tint: Color?
    @StateObject private var viewModel = DoNotSellViewModel()

    public init(
        title: String = DoNotSellToggleRow.defaultTitle,
        caption: String? = DoNotSellToggleRow.defaultCaption,
        tint: Color? = nil
    ) {
        self.title = title
        self.caption = caption
        self.tint = tint
    }

    public var body: some View {
        Toggle(isOn: $viewModel.doNotSell) {
            VStack(alignment: .leading, spacing: Layout.textSpacing) {
                Text(title)
                    .foregroundStyle(.primary)
                if let caption {
                    Text(caption)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .tint(tint)
    }
}

/// Mirrors the persisted choice: writes go to `GMPrivacy.doNotSell`, and a change made
/// elsewhere (another screen, a reset) is reflected back.
@MainActor
public final class DoNotSellViewModel: ObservableObject {
    @Published public var doNotSell: Bool {
        didSet {
            guard doNotSell != GMPrivacy.doNotSell else { return }
            GMPrivacy.doNotSell = doNotSell
        }
    }

    private var observation: GMPrivacy.Observation?

    public init() {
        doNotSell = GMPrivacy.doNotSell
        observation = GMPrivacy.observeDoNotSell { [weak self] value in
            Task { @MainActor [weak self] in
                self?.doNotSell = value
            }
        }
    }

    deinit {
        observation?.cancel()
    }
}
#endif
