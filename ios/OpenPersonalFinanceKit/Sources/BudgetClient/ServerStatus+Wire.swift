import Domain

extension ServerStatus {
    init(wire: Financekit_V1_GetStatusResponse) {
        self.init(
            keyName: wire.keyName,
            serverVersion: wire.serverVersion
        )
    }
}
