//
//  RevealEffectCalculationsTests.swift
//  GlistenTests
//

import Testing
@testable import GlistenLogic

struct RevealEffectCalculationsTests {

    // MARK: - Fade

    @Test func fadeAtZero() {
        let r = RevealEffectCalculations.fade(progress: 0.0)
        #expect(r.opacity == 0.0)
    }

    @Test func fadeAtHalf() {
        let r = RevealEffectCalculations.fade(progress: 0.5)
        #expect(abs(r.opacity - 0.5) < 0.001)
    }

    @Test func fadeAtFull() {
        let r = RevealEffectCalculations.fade(progress: 1.0)
        #expect(r.opacity == 1.0)
    }

    // MARK: - Blur

    @Test func blurAtZero() {
        let r = RevealEffectCalculations.blur(progress: 0.0)
        #expect(abs(r.blurRadius - 50.0) < 0.001)
    }

    @Test func blurAtHalf() {
        let r = RevealEffectCalculations.blur(progress: 0.5)
        #expect(abs(r.blurRadius - 25.0) < 0.001)
    }

    @Test func blurAtFull() {
        let r = RevealEffectCalculations.blur(progress: 1.0)
        #expect(abs(r.blurRadius) < 0.001)
    }

    // MARK: - Pixelate

    @Test func pixelateAtZero() {
        let r = RevealEffectCalculations.pixelate(progress: 0.0)
        #expect(abs(r.scale - 0.05) < 0.001)
        #expect(abs(r.blurRadius - 3.0) < 0.001)
    }

    @Test func pixelateAtHalf() {
        let r = RevealEffectCalculations.pixelate(progress: 0.5)
        #expect(abs(r.scale - 0.525) < 0.001)
        #expect(abs(r.blurRadius - 1.5) < 0.001)
    }

    @Test func pixelateAtFull() {
        let r = RevealEffectCalculations.pixelate(progress: 1.0)
        #expect(abs(r.scale - 1.0) < 0.001)
        #expect(abs(r.blurRadius) < 0.001)
    }

    // MARK: - Zoom

    @Test func zoomAtZero() {
        let r = RevealEffectCalculations.zoom(progress: 0.0)
        #expect(abs(r.scale - 2.0) < 0.001)
    }

    @Test func zoomAtHalf() {
        let r = RevealEffectCalculations.zoom(progress: 0.5)
        #expect(abs(r.scale - 1.5) < 0.001)
    }

    @Test func zoomAtFull() {
        let r = RevealEffectCalculations.zoom(progress: 1.0)
        #expect(abs(r.scale - 1.0) < 0.001)
    }

    // MARK: - Slide Up

    @Test func slideUpAtZero() {
        let r = RevealEffectCalculations.slideUp(progress: 0.0, height: 800)
        #expect(abs(r.offsetY - 800.0) < 0.001)
    }

    @Test func slideUpAtHalf() {
        let r = RevealEffectCalculations.slideUp(progress: 0.5, height: 800)
        #expect(abs(r.offsetY - 400.0) < 0.001)
    }

    @Test func slideUpAtFull() {
        let r = RevealEffectCalculations.slideUp(progress: 1.0, height: 800)
        #expect(abs(r.offsetY) < 0.001)
    }

    // MARK: - Bubbles

    @Test func bubblesAtZero() {
        let r = RevealEffectCalculations.bubbles(progress: 0.0)
        #expect(abs(r.blurRadius - 50.0) < 0.001)
    }

    @Test func bubblesAtHalf() {
        let r = RevealEffectCalculations.bubbles(progress: 0.5)
        #expect(abs(r.blurRadius - 25.0) < 0.001)
    }

    @Test func bubblesAtFull() {
        let r = RevealEffectCalculations.bubbles(progress: 1.0)
        #expect(abs(r.blurRadius) < 0.001)
    }

    // MARK: - Slide Down

    @Test func slideDownAtZero() {
        let r = RevealEffectCalculations.slideDown(progress: 0.0, height: 800)
        #expect(abs(r.offsetY - -800.0) < 0.001)
    }

    @Test func slideDownAtHalf() {
        let r = RevealEffectCalculations.slideDown(progress: 0.5, height: 800)
        #expect(abs(r.offsetY - -400.0) < 0.001)
    }

    @Test func slideDownAtFull() {
        let r = RevealEffectCalculations.slideDown(progress: 1.0, height: 800)
        #expect(abs(r.offsetY) < 0.001)
    }
}
