import CircuiteFoundation
import CircuiteFoundationCrypto
import Database
import DatabaseTypesFoundation
import DesignDatabaseRuntime
import Foundation
import DFTDesignDatabaseSchema

public struct DFTDatabaseRuntimeStateReader: Sendable {
    public init() {}

    public func read(
        expectedRoot: ContentDigest,
        from reads: DesignDatabaseRuntimeReadSnapshot,
        budget: DFTDatabaseReadBudget
    ) async throws -> DFTDatabaseState {
        var partition = DirectoryPath<DFTDatabaseFacetPage>()
        partition.set(
            DFTDatabaseFacetPage.fields.facetID,
            to: DFTDatabaseFacet.design.rawValue
        )
        partition.set(
            DFTDatabaseFacetPage.fields.documentDigest,
            to: expectedRoot.hexadecimalValue
        )
        var pages: [DFTDatabaseFacetPage] = []
        pages.reserveCapacity(min(budget.maximumPageCount, budget.pageFetchLimit))
        var continuation: DatabaseScanContinuation?
        var payloadByteCount = 0
        repeat {
            let page = try await reads.scan(
                DFTDatabaseFacetPage.self,
                in: partition,
                after: continuation,
                limit: budget.pageFetchLimit
            )
            guard page.items.count <= budget.maximumPageCount - pages.count else {
                throw DFTDatabaseReadError.pageBudgetExceeded(
                    limit: budget.maximumPageCount
                )
            }
            for item in page.items {
                _ = try budget.documentCapacity(item.documentByteCount)
                payloadByteCount = try budget.addingPayloadBytes(item.payload.count, to: payloadByteCount)
            }
            pages.append(contentsOf: page.items)
            continuation = page.continuation
        } while continuation != nil
        return try decode(pages: pages, expectedRoot: expectedRoot,
                          payloadByteCount: payloadByteCount, budget: budget)
    }

    private func decode(
        pages: [DFTDatabaseFacetPage],
        expectedRoot: ContentDigest,
        payloadByteCount: Int,
        budget: DFTDatabaseReadBudget
    ) throws -> DFTDatabaseState {
        guard let first = pages.first else {
            throw DFTDatabaseReadError.missingFacetPages
        }
        let ordered = pages.sorted { $0.ordinal < $1.ordinal }
        guard first.documentDigest == expectedRoot.hexadecimalValue,
              first.pageCount == UInt64(ordered.count),
              ordered.allSatisfy({ page in
                  page.facetID == DFTDatabaseFacet.design.rawValue
                      && page.pageCount == first.pageCount
                      && page.documentByteCount == first.documentByteCount
                      && page.documentDigest == first.documentDigest
              }) else {
            throw DFTDatabaseReadError.inconsistentPageMetadata
        }
        for (index, page) in ordered.enumerated() {
            guard page.ordinal == UInt64(index) else {
                throw DFTDatabaseReadError.nonContiguousPages
            }
        }
        let capacity = try budget.documentCapacity(first.documentByteCount)
        guard payloadByteCount == capacity else {
            throw DFTDatabaseReadError.byteCountMismatch(
                expected: first.documentByteCount, actual: UInt64(payloadByteCount)
            )
        }
        var data = Data()
        data.reserveCapacity(capacity)
        for page in ordered {
            page.payload.withUnsafeBytes { bytes in
                data.append(bytes.bindMemory(to: UInt8.self))
            }
        }
        guard let actualByteCount = UInt64(exactly: data.count),
              actualByteCount == first.documentByteCount else {
            throw DFTDatabaseReadError.byteCountMismatch(
                expected: first.documentByteCount,
                actual: UInt64(data.count)
            )
        }
        let actualRoot = try SHA256ContentDigester().digest(data: data)
        guard actualRoot == expectedRoot else {
            throw DFTDatabaseReadError.facetRootMismatch(
                expected: expectedRoot,
                actual: actualRoot
            )
        }
        do {
            return try DFTDatabaseCanonicalCodec.decode(data)
        } catch let error {
            throw DFTDatabaseReadError.decodeFailed(error)
        }
    }
}
