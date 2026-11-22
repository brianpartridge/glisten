//
//  BrushingActivityFloatingControlTests.swift
//  GlistenTests
//

import Clocks
import ConcurrencyExtras
import Dependencies
import DependenciesTestSupport
import Foundation
import Testing
@testable import GlistenCore

// The suite does not set `date` or `continuousClock`. Each view model captures them from
// `BrushTime` at init. A value set here would override the captured value inside the timer task.
@Suite(.serialized, .dependencies {
    $0.calendar = testCalendar
    $0.withRandomNumberGenerator = WithRandomNumberGenerator(SeededRandomNumberGenerator(seed: 0))
    try $0.bootstrapDatabase()
})
@MainActor
struct BrushingActivityFloatingControlTests {
    private func makeViewModel(time: BrushTime, controlStyle: BrushingControlStyle) -> BrushingActivityViewModel {
        let manager = ProfileManager()
        let profile = Profile(name: "Test", birthday: testBirthday)
        manager.addProfile(profile)
        return withDependencies {
            $0.continuousClock = time.clock
            $0.date = DateGenerator { time.now }
        } operation: {
            BrushingActivityViewModel(
                profileManager: manager,
                profile: profile,
                photoService: FakePhotoService(),
                dismiss: {},
                brushingDuration: 5,
                controlStyle: controlStyle
            )
        }
    }

    /// Runs the 3 s countdown and the 5 s brush.
    private func brushToCompletion(_ viewModel: BrushingActivityViewModel, time: BrushTime) async {
        viewModel.viewAppeared()
        await time.advance(seconds: 3)
        await time.advance(seconds: 5)
    }

    @Test func theDefaultStyleIsLegacy() {
        let viewModel = makeViewModel(time: BrushTime(), controlStyle: .legacy)
        #expect(viewModel.state.controlStyle == .legacy)
        #expect(viewModel.state.floatingControlCorner == .bottomTrailing)
        #expect(viewModel.state.isFloatingControlVisible)
    }

    @Test func snappingMovesTheControlToTheCorner() {
        let viewModel = makeViewModel(time: BrushTime(), controlStyle: .floating)

        viewModel.floatingControlSnapped(to: .topLeading)

        #expect(viewModel.state.floatingControlCorner == .topLeading)
    }

    @Test func theFloatingControlFadesOutAfterCompletion() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let viewModel = makeViewModel(time: time, controlStyle: .floating)

            await brushToCompletion(viewModel, time: time)
            #expect(viewModel.state.brushingState == .completed)
            #expect(viewModel.state.isFloatingControlVisible)

            await time.advance(seconds: 2.4)
            #expect(viewModel.state.isFloatingControlVisible)

            await time.advance(seconds: 0.1)
            #expect(viewModel.state.isFloatingControlVisible == false)

            viewModel.viewDisappeared()
        }
    }

    @Test func leavingTheScreenCancelsTheFade() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let viewModel = makeViewModel(time: time, controlStyle: .floating)
            await brushToCompletion(viewModel, time: time)

            viewModel.viewDisappeared()
            await time.advance(seconds: 3)

            #expect(viewModel.state.isFloatingControlVisible)
        }
    }

    @Test func theLegacyStyleStartsNoFade() async {
        await withMainSerialExecutor {
            let time = BrushTime()
            let viewModel = makeViewModel(time: time, controlStyle: .legacy)
            await brushToCompletion(viewModel, time: time)

            await time.advance(seconds: 3)

            #expect(viewModel.state.isFloatingControlVisible)
            viewModel.viewDisappeared()
        }
    }

    @Test func theFloatingControlIsTheConfettiOrigin() {
        let viewModel = makeViewModel(time: BrushTime(), controlStyle: .floating)

        viewModel.completionCardCentered(at: CGPoint(x: 1, y: 2))
        #expect(viewModel.state.showConfetti == false)

        viewModel.confettiOriginChanged(to: CGPoint(x: 300, y: 700))
        #expect(viewModel.state.showConfetti)
        #expect(viewModel.state.emojiCenter == CGPoint(x: 300, y: 700))
    }

    @Test func theLegacyCompletionCardIsTheConfettiOrigin() {
        let viewModel = makeViewModel(time: BrushTime(), controlStyle: .legacy)

        viewModel.completionCardCentered(at: CGPoint(x: 1, y: 2))

        #expect(viewModel.state.showConfetti)
        #expect(viewModel.state.emojiCenter == CGPoint(x: 1, y: 2))
    }
}
