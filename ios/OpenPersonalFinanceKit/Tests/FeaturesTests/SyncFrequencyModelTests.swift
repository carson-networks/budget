import Domain
import Fakes
import Features
import Foundation
import Testing

struct SyncFrequencyModelTests {
    @Test func appliesTheSavedChoiceAtLaunchAndShowsIt() async {
        let store = InMemoryScheduleStore(frequency: .daily)
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)

        await model.applySavedFrequency()

        #expect(model.frequency == .daily)
        #expect(!model.failed)
        #expect(await delivery.applied == [.daily])
    }

    @Test func showsOffWithoutASavedChoice() async {
        let store = InMemoryScheduleStore()
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)

        await model.applySavedFrequency()

        #expect(model.frequency == .off)
        #expect(await delivery.applied.isEmpty)
    }

    @Test func selectingAppliesTheChoice() async throws {
        let store = InMemoryScheduleStore()
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)

        await model.select(.hourly)

        #expect(model.frequency == .hourly)
        #expect(!model.isSaving)
        #expect(await delivery.applied == [.hourly])
        #expect(try await store.frequency() == .hourly)
    }

    @Test func selectingTheCurrentChoiceDoesNothing() async {
        let store = InMemoryScheduleStore(frequency: .weekly)
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)
        await model.applySavedFrequency()

        await model.select(.weekly)

        #expect(await delivery.applied == [.weekly])
    }

    @Test func aFailedChoicePutsTheOldOneBack() async {
        let store = InMemoryScheduleStore(frequency: .daily)
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)
        await model.applySavedFrequency()

        await store.setInjectedError(CocoaError(.fileWriteUnknown))
        await model.select(.hourly)
        #expect(model.frequency == .daily)
        #expect(model.failed)

        await store.setInjectedError(nil)
        await model.select(.hourly)
        #expect(model.frequency == .hourly)
        #expect(!model.failed)
    }

    @Test func reportsAFailedLaunch() async {
        let store = InMemoryScheduleStore(frequency: .daily)
        await store.setInjectedError(CocoaError(.fileReadUnknown))
        let delivery = FakeBackgroundDelivery()
        let model = SyncFrequencyModel(store: store, delivery: delivery)

        await model.applySavedFrequency()

        #expect(model.failed)
        #expect(model.frequency == .off)
    }
}
