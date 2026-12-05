import Domain
import Foundation

// Names its stream so a token handed to the wrong account is rejected, as FinanceKit rejects foreign tokens.
struct FakeHistoryToken: Codable {
    let stream: String
    let position: Int

    static func streamChunks(
        _ chunks: [WalletTransactionChunk],
        stream: String,
        since token: Data?
    ) throws -> [WalletTransactionChunk] {
        let start = try position(from: token, stream: stream, chunkCount: chunks.count)
        guard start < chunks.count else { return [] }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try (start..<chunks.count).map { index in
            let chunk = chunks[index]
            let newToken = try encoder.encode(FakeHistoryToken(stream: stream, position: index + 1))
            return WalletTransactionChunk(
                inserted: chunk.inserted,
                updated: chunk.updated,
                deleted: chunk.deleted,
                newToken: newToken
            )
        }
    }

    private static func position(from token: Data?, stream: String, chunkCount: Int) throws -> Int {
        guard let token, !token.isEmpty else { return 0 }
        guard let decoded = try? JSONDecoder().decode(FakeHistoryToken.self, from: token),
            decoded.stream == stream,
            (0...chunkCount).contains(decoded.position)
        else {
            throw FinanceDataError.invalidToken
        }
        return decoded.position
    }
}
