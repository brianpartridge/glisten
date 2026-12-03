import Testing

// TEMP: proves that a failing test fails the CI check. Remove before merge.
@Test func ciCheckFailsOnAFailingTest() {
    #expect(Bool(false))
}
