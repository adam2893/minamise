import SwiftUI

/// One-screen onboarding shown on first launch only.
struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            VStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)

                Text("Minamise")
                    .font(.largeTitle.bold())

                Text("Shrink video, photos, and audio — right on your device.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(alignment: .leading, spacing: 16) {
                OnboardingStep(
                    icon: "square.and.arrow.down",
                    title: "Pick a file",
                    subtitle: "From Files or Photos — one or many."
                )
                OnboardingStep(
                    icon: "slider.horizontal.3",
                    title: "Choose a profile",
                    subtitle: "HEVC, H.264, JPEG, MP3, or strip metadata."
                )
                OnboardingStep(
                    icon: "arrow.down.circle",
                    title: "Tap Start",
                    subtitle: "Minamise compresses locally — nothing leaves your phone."
                )
            }
            .padding(.horizontal, 8)

            Spacer()

            Button {
                dismiss()
            } label: {
                Text("Get Started")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal)
            .accessibilityIdentifier("onboardingGetStarted")
        }
        .padding()
        .interactiveDismissDisabled(true)
    }
}

private struct OnboardingStep: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.title2)
                .frame(width: 32)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
