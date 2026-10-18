import SwiftUI
import StoreKit

/// Optional development support. All Minamise features remain free.
struct SupportView: View {

    @State private var store = TipStore()

    private func purchase(_ product: Product) {
        Task { await store.purchase(product) }
    }

    var body: some View {
        Form {
            Section {
                Text("Minamise is free to use — every profile and feature stays unlocked. Tips are optional and only help fund development.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Section {
                if store.isLoading && store.products.isEmpty {
                    HStack {
                        ProgressView()
                        Text("Loading tips…")
                            .foregroundStyle(.secondary)
                    }
                } else if store.products.isEmpty {
                    Text(store.errorMessage ?? String(localized: "Tips aren’t available on this device yet."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.products, id: \.id) { product in
                        Button {
                            purchase(product)
                        } label: {
                            HStack(spacing: 12) {
                                // In-list branding. System payment sheet icon comes from
                                // App Store Connect → each IAP → Image (1024×1024).
                                Image("TipIcon")
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 40, height: 40)
                                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .accessibilityHidden(true)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(product.displayName)
                                        .foregroundStyle(.primary)
                                    if !product.description.isEmpty {
                                        Text(product.description)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Text(product.displayPrice)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(store.isLoading)
                    }
                }
            } header: {
                Text("Tip jar")
            } footer: {
                Text("Tips do not unlock features, remove limits, or change encoding quality.")
            }

            if let status = store.statusMessage {
                Section {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            if let error = store.errorMessage, !store.products.isEmpty {
                Section {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Support")
        .task {
            await store.loadProducts()
        }
    }
}

#Preview {
    NavigationStack {
        SupportView()
    }
}
