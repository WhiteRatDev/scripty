import ScriptableXCore
import SwiftUI
import UIKit

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct SXCard<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        content
            .padding(SXTheme.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                    .fill(SXTheme.secondaryBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                    .stroke(SXTheme.separator, lineWidth: 1)
            )
    }
}

struct SXPill: View {
    let title: String
    var color: Color = SXTheme.textSecondary

    var body: some View {
        Text(title)
            .font(.system(size: 10, weight: .semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.14))
            .clipShape(Capsule())
    }
}

struct SXIconButton: View {
    let systemName: String
    var tint: Color = SXTheme.textPrimary
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 38, height: 38)
                .background(SXTheme.fill)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct SXEmptyState: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 34, weight: .light))
                .foregroundColor(SXTheme.accent)
                .padding(18)
                .background(SXTheme.accentSoft)
                .clipShape(Circle())
            Text(title)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(SXTheme.textPrimary)
            Text(message)
                .font(.system(size: 13))
                .foregroundColor(SXTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(SXTheme.accent)
            }
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct SXToast: View {
    let message: String
    var isError: Bool = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "xmark.octagon.fill" : "checkmark.circle.fill")
                .foregroundColor(isError ? SXTheme.error : SXTheme.success)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(SXTheme.textPrimary)
                .lineLimit(3)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(SXTheme.elevatedBackground)
                .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(isError ? SXTheme.errorSoft : SXTheme.separator, lineWidth: 1)
        )
        .padding(.horizontal, 20)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(SXTheme.textTertiary)
                .tracking(0.8)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundColor(SXTheme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension View {
    func sxCardStyle() -> some View {
        padding(16)
            .background(
                RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                    .fill(SXTheme.secondaryBackground)
            )
            .overlay(
                RoundedRectangle(cornerRadius: SXTheme.cornerRadius, style: .continuous)
                    .stroke(SXTheme.separator, lineWidth: 1)
            )
    }

    func sxHideScrollBackground() -> some View {
        scrollContentBackground(.hidden)
    }
}
