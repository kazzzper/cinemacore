import SwiftUI
import CinemacoreCore

/// Dedicated management page for catalog source selection and server endpoints.
struct ServerHubScreen: View {
    let app: AppModel

    @State private var gatewayDraft = ""
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            CinemaAtmosphere()

            ScrollView {
                VStack(alignment: .leading, spacing: Layout.spacing5) {
                    statusBanner

                    VStack(alignment: .leading, spacing: Layout.spacing3) {
                        sectionHeader("CATALOG SOURCE")
                        sourceCard(
                            mode: .builtIn,
                            title: "Built-in Direct",
                            subtitle: "Connects directly to MovieBox gateways with local signing.",
                            icon: "bolt.horizontal.circle.fill"
                        )
                        sourceCard(
                            mode: .streamHype,
                            title: "StreamHype Web",
                            subtitle: "Catalog from TMDB; playback opens the in-app web player.",
                            icon: "globe"
                        )
                        sourceCard(
                            mode: .gateway,
                            title: "Gateway Server",
                            subtitle: "Routes catalog and streams through your own Go gateway.",
                            icon: "server.rack"
                        )
                    }

                    if app.settings.sourceMode == .gateway {
                        gatewayEditor
                    }
                }
                .padding(.horizontal, Layout.spacing4)
                .padding(.vertical, Layout.spacing5)
            }
        }
        .navigationTitle("Source & Server Hub")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            gatewayDraft = app.settings.gatewayURL ?? ""
        }
    }

    private var statusBanner: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(app.isSwitchingSource ? theme.accent.color : (app.isLive ? theme.accent.color : theme.brand.color))
                .frame(width: 10, height: 10)

            VStack(alignment: .leading, spacing: 2) {
                Text(app.isSwitchingSource ? "Switching source…" : (app.isLive ? "Connected" : "Degraded / Offline"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(theme.textPrimary.color)
                Text(app.sourceNote)
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary.color)
            }
            Spacer()
            if app.isSwitchingSource {
                ProgressView().controlSize(.small)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.surface.color)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75)
        )
    }

    private func sourceCard(
        mode: CatalogResolver.SourceMode,
        title: String,
        subtitle: String,
        icon: String
    ) -> some View {
        let selected = app.settings.sourceMode == mode
        return Button {
            Task { await app.setSourceMode(mode) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(selected ? theme.brand.color : theme.textSecondary.color)
                    .frame(width: 36, height: 36)
                    .background(
                        Circle()
                            .fill(selected ? theme.brand.color.opacity(0.15) : theme.surfaceElevated.color)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(theme.textPrimary.color)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(theme.textSecondary.color)
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? theme.brand.color : theme.separator.color)
            }
            .padding(14)
            .frame(minHeight: 68)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(selected ? theme.surfaceElevated.color : theme.surface.color)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        selected ? theme.brand.color.opacity(0.85) : Color.white.opacity(0.08),
                        lineWidth: selected ? 1.5 : 0.75
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var gatewayEditor: some View {
        VStack(alignment: .leading, spacing: Layout.spacing3) {
            sectionHeader("GATEWAY ENDPOINT")

            VStack(alignment: .leading, spacing: 12) {
                TextField("http://192.168.1.20:8080", text: $gatewayDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.surfaceElevated.color)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75)
                    )

                Text("Use your machine's LAN address; 127.0.0.1 on the phone is the phone itself.")
                    .font(.caption)
                    .foregroundStyle(theme.textSecondary.color)

                Button {
                    Task {
                        await app.setGatewayURL(gatewayDraft.isEmpty ? nil : gatewayDraft)
                    }
                } label: {
                    Text("Apply & Reconnect")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            Capsule(style: .continuous)
                                .fill(theme.brand.color)
                        )
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .disabled(gatewayDraft == (app.settings.gatewayURL ?? ""))
                .opacity(gatewayDraft == (app.settings.gatewayURL ?? "") ? 0.5 : 1)
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.surface.color)
            )
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .tracking(1.1)
            .foregroundStyle(theme.textSecondary.color)
    }
}
