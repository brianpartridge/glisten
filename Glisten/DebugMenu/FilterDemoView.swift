//
//  FilterDemoView.swift
//  Glisten
//
//  Compiled only when DEBUG_MENU is set.
//

#if DEBUG_MENU
import GlistenCore
import SwiftUI

/// A grid of photos sampled from the album of a profile, with the selected filter applied.
/// The segmented control switches the filter. A tap on a photo shows it at full width.
struct FilterDemoView: View {
    @State var viewModel: FilterDemoViewModel
    @State private var enlargedSample: FilterDemoViewModel.Sample?

    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        ScrollView {
            FilterButtons(selection: viewModel.state.selection) { choice in
                Task { await viewModel.choiceSelected(choice) }
            }

            if let message = viewModel.state.message {
                Text(message)
                    .foregroundStyle(.secondary)
                    .padding()
            }

            LazyVGrid(columns: columns, spacing: 8) {
                ForEach(viewModel.state.samples) { sample in
                    DemoImage(data: sample.image(for: viewModel.state.selection))
                        .onTapGesture { enlargedSample = sample }
                }
            }
            .padding()
        }
        .navigationTitle("Filter Demo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if viewModel.state.isLoading {
                    ProgressView()
                } else {
                    Button("New Photos", systemImage: "shuffle") {
                        Task { await viewModel.reshuffleButtonTapped() }
                    }
                }
            }
        }
        .sheet(item: $enlargedSample) { sample in
            EnlargedSampleView(sample: sample, viewModel: viewModel)
        }
        .task { await viewModel.viewAppeared() }
    }
}

/// A row of filter buttons that scrolls sideways. The selected filter is tinted.
private struct FilterButtons: View {
    let selection: FilterDemoViewModel.Choice
    let onSelect: (FilterDemoViewModel.Choice) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FilterDemoViewModel.choices) { choice in
                        Button(choice.title) { onSelect(choice) }
                            .buttonStyle(.bordered)
                            .tint(choice == selection ? .accentColor : .secondary)
                            .fontWeight(choice == selection ? .semibold : .regular)
                            .id(choice.id)
                    }
                }
                .padding(.horizontal)
            }
            .onChange(of: selection) { _, newValue in
                withAnimation { proxy.scrollTo(newValue.id, anchor: .center) }
            }
        }
    }
}

/// One sample at full width, with the original and each filter that is done.
private struct EnlargedSampleView: View {
    let sample: FilterDemoViewModel.Sample
    let viewModel: FilterDemoViewModel

    /// The current sample from the view model, so filters that finish later show too.
    private var current: FilterDemoViewModel.Sample {
        viewModel.state.samples.first { $0.id == sample.id } ?? sample
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(FilterDemoViewModel.choices) { choice in
                        if let data = current.image(for: choice), let image = UIImage(data: data) {
                            Text(choice.title).font(.headline)
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .clipShape(.rect(cornerRadius: 8))
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("Compare")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
#endif
