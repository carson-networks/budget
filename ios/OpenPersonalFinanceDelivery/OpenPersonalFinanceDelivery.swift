import ExtensionFoundation
import FinanceKit
import Live

@main
final class OpenPersonalFinanceDeliveryExtension: BackgroundDeliveryExtension {
    private let runner = BackgroundDeliveryRunner()

    required init() {}

    func didReceiveData(for types: [FinanceStore.BackgroundDataType]) async {
        await runner.didReceiveData()
    }

    func willTerminate() async {
        await runner.willTerminate()
    }
}
