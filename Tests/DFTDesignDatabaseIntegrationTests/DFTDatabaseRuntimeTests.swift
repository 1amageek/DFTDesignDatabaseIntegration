import DFTCore
import LogicDesignDatabaseRuntimeAdapter
import LogicDesignDatabaseSchema
import LogicIR
import PDKCore
import PDKDesignDatabaseRuntimeAdapter
import PDKDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseRuntimeAdapter
import StandardCellLibraryDesignDatabaseSchema
import TimingCore
import TimingDesignDatabaseRuntimeAdapter
import TimingDesignDatabaseSchema
import CircuiteFoundation
import CircuiteFoundationCrypto
import Database
import DesignDatabaseCore
import DesignDatabaseRuntime
import Foundation
import DFTDesignDatabaseSchema
import DFTDesignDatabaseRuntimeAdapter
import Testing

@Suite(.timeLimit(.minutes(1)))
struct DFTDatabaseRuntimeTests {
    @Test func exactDependenciesPublicationAndBoundedReadLifecycle() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("dft-runtime-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            do { try FileManager.default.removeItem(at: directory) }
            catch { Issue.record("The SQLite fixture could not remove its directory: \(error)") }
        }
        let containers = DFTSQLiteTestContainerProvider(
            path: directory.appendingPathComponent("database.sqlite").path
        )
        let authorizer = DFTReadTestAuthorizer()
        let registration = try DesignDatabaseRuntimeRegistrationBuilder().build(
            schemaVersion: Schema.Version(1, 0, 0),
            contributions: [
                PDKDesignDatabaseRuntimeAdapter().contribution(),
                StandardCellLibraryDesignDatabaseRuntimeAdapter().contribution(),
                LogicDesignDatabaseRuntimeAdapter().contribution(),
                TimingDesignDatabaseRuntimeAdapter().contribution(),
                DFTDesignDatabaseRuntimeAdapter().contribution(),
            ]
        )
        let locator = try DesignDatabaseLocator(namespace: "tests", segments: ["dft-integration"])
        let databaseID = try DesignDatabaseID(high: 81, low: 82)
        let scope = try DesignAuthorizationSubjectScopeID(high: 83, low: 84)
        let capabilities = try DesignCapabilitySet([])
        let provider = DesignDatabaseRuntimeProvider(
            registration: registration, containerProvider: containers,
            authorizationSubjectScopeID: scope,
            creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([
                .read, .proposeCandidate, .inspectOwnOperationOutcome, .retain,
            ]), authorizer: authorizer
        )
        let genesisRequest = try DesignDatabaseRuntimeGenesisRequest(
            locator: locator, databaseID: databaseID,
            genesisRevisionID: DesignRevisionID(high: 0, low: 1),
            authorizationSubjectScopeID: scope,
            operationID: DesignDatabaseOperationID(rawValue: "create-dft"),
            declaredFeatureCapabilities: capabilities,
            initialSchemaBundle: registration.designSchemaBundle,
            registrationDigest: registration.registrationDigest
        )
        let handle = try await provider.create(DesignDatabaseCreateRequest(
            locator: locator, databaseID: databaseID,
            genesisRevisionID: genesisRequest.genesisRevisionID,
            operationID: genesisRequest.operationID,
            initialSchemaBundle: registration.designSchemaBundle,
            declaredFeatureCapabilities: capabilities, requestDigest: genesisRequest.requestDigest
        ))
        defer {
            _ = await handle.close()
            _ = await provider.close()
        }
        let closedGenesis = try await handle.openSnapshot(at: handle.genesisRevision)
        #expect(await closedGenesis.close() == .closed)
        do {
            _ = try await DFTDesignDatabaseSnapshotReader().readState(
                from: closedGenesis, budget: DFTDatabaseReadBudget()
            )
            Issue.record("A closed absent DFT facet returned successful state.")
        } catch DesignDatabaseRuntimeReadError.snapshotClosed {}

        let inputs = try DFTRuntimeInputs()
        let pdkReceipt = try await publish(.pdk(inputs.pdk), at: handle.genesisRevision,
            operation: "publish-pdk", handle: handle)
        let pdkRoot = try root(PDKDatabaseFacet.process.designFacetID, in: pdkReceipt)
        let library = try StandardCellLibraryState(libraryID: "fixture-library", pdk: inputs.pdk,
            sourcePDK: PDKDatabaseFacetSourceBinding(sourceRevision: pdkReceipt.candidateRevision, sourceRootDigest: pdkRoot),
            views: inputs.views)
        let libraryReceipt = try await publish(.library(library), at: pdkReceipt.candidateRevision,
            operation: "publish-library", handle: handle)
        let rtlReceipt = try await publish(.logic(.rtl(inputs.rtl)), at: libraryReceipt.candidateRevision,
            operation: "publish-rtl", handle: handle)
        let rtlRoot = try root(LogicDatabaseFacet.rtl.designFacetID, in: rtlReceipt)
        let gateReceipt = try await publish(.logic(.gate(inputs.gate, sourceRTL:
            LogicDatabaseFacetSourceBinding(sourceRevision: rtlReceipt.candidateRevision, sourceFacet: .rtl, sourceRootDigest: rtlRoot))),
            at: rtlReceipt.candidateRevision, operation: "publish-gate", handle: handle)
        let gateRoot = try root(LogicDatabaseFacet.gate.designFacetID, in: gateReceipt)
        let libraryRoot = try root(StandardCellLibraryDatabaseFacet.library.designFacetID, in: gateReceipt)
        func timing(at revision: DesignRevisionReference, metadata: [String: String] = [:]) throws -> TimingDatabaseState {
            try TimingDatabaseState(sourceLogic: LogicDatabaseExactFacetBinding(sourceRevision: revision,
                sourceFacet: .gate, sourceRootDigest: gateRoot),
                sourceLibrary: StandardCellLibraryFacetSourceBinding(sourceRevision: revision, sourceRootDigest: libraryRoot),
                designArtifact: inputs.designArtifact, constraintArtifact: inputs.constraintArtifact,
                design: inputs.design, constraints: inputs.constraints, libraries: inputs.libraries, metadata: metadata)
        }
        let timingReceipt = try await publish(.timing(timing(at: gateReceipt.candidateRevision)),
            at: gateReceipt.candidateRevision, operation: "publish-timing", handle: handle)
        let timingRoot = try root(TimingDatabaseFacet.timing.designFacetID, in: timingReceipt)
        func dft(revision: DesignRevisionReference? = nil, wrong: DFTFacetInvalidation.Dependency? = nil,
            omitTiming: Bool = false) throws -> DFTDatabaseState {
            let revision = revision ?? timingReceipt.candidateRevision
            return try DFTDatabaseState(sourceLogic: LogicDatabaseExactFacetBinding(sourceRevision: revision,
                sourceFacet: .gate, sourceRootDigest: wrong == .logic ? inputs.designArtifact.digest : gateRoot),
                sourceLibrary: StandardCellLibraryFacetSourceBinding(sourceRevision: revision,
                    sourceRootDigest: wrong == .standardCellLibrary ? inputs.designArtifact.digest : libraryRoot),
                sourceTiming: omitTiming ? nil : TimingDatabaseFacetSourceBinding(sourceRevision: revision,
                    sourceRootDigest: wrong == .timing ? inputs.designArtifact.digest : timingRoot),
                sourceArtifact: inputs.scanArtifact, scanPlan: inputs.scanPlan)
        }
        for dependency in [DFTFacetInvalidation.Dependency.logic, .standardCellLibrary, .timing] {
            try await expectRefusal(.dft(dft(wrong: dependency)), at: timingReceipt.candidateRevision,
                operation: "wrong-root-\(dependency.rawValue)", code: "DFT_DEPENDENCY_ROOT_MISMATCH", handle: handle)
        }
        try await expectRefusal(.dft(dft(revision: handle.genesisRevision)), at: timingReceipt.candidateRevision,
            operation: "wrong-revision", code: "DFT_DEPENDENCY_REVISION_MISMATCH", handle: handle)
        try await expectRefusal(.dft(dft(revision: handle.genesisRevision)), at: handle.genesisRevision,
            operation: "missing-source-roots", code: "DFT_DEPENDENCY_ROOT_MISMATCH", handle: handle)
        let withoutTiming = try dft(revision: gateReceipt.candidateRevision, omitTiming: true)
        let noTimingReceipt = try await publish(.dft(withoutTiming), at: gateReceipt.candidateRevision,
            operation: "publish-without-timing", handle: handle)
        let noTimingSnapshot = try await handle.openSnapshot(at: noTimingReceipt.candidateRevision)
        defer { _ = await noTimingSnapshot.close() }
        let reader = DFTDesignDatabaseSnapshotReader()
        let noTiming = try await reader.readState(from: noTimingSnapshot, budget: DFTDatabaseReadBudget())
        #expect(noTiming.dft == withoutTiming && noTiming.invalidation == nil)
        #expect(await noTimingSnapshot.close() == .closed)
        let admitted = try dft()
        let dftReceipt = try await publish(.dft(admitted), at: timingReceipt.candidateRevision,
            operation: "publish-dft", handle: handle)
        let candidate = try await handle.openSnapshot(at: dftReceipt.candidateRevision)
        defer { _ = await candidate.close() }
        let current = try await reader.readState(from: candidate, budget: DFTDatabaseReadBudget())
        #expect(current.dft == admitted && current.invalidation == nil && current.isSemanticallyCurrent)
        let document = try DFTDatabaseCanonicalDocument(state: admitted)
        let canonicalByteCount = try DFTDatabaseCanonicalCodec.encode(admitted).count
        let exactBudget = try DFTDatabaseReadBudget(maximumDocumentByteCount: canonicalByteCount)
        #expect(try await reader.readState(from: candidate, budget: exactBudget) == current)
        do {
            _ = try await reader.readState(from: candidate, budget: DFTDatabaseReadBudget(maximumDocumentByteCount: canonicalByteCount - 1))
            Issue.record("DFT bytes exceeded the caller limit.")
        } catch DFTDatabaseReadError.documentByteBudgetExceeded {}
        let originalPage = try #require(document.pages.first)
        #expect(document.pages.count == 1)
        var corruptPage = originalPage
        corruptPage.documentByteCount = UInt64.max
        try await containers.rewriteDFTPage(corruptPage)
        do {
            _ = try await reader.readState(from: candidate, budget: exactBudget)
            Issue.record("Unbounded DFT metadata reached buffer reservation.")
        } catch DFTDatabaseReadError.documentByteBudgetExceeded {}
        corruptPage.documentByteCount = 1
        try await containers.rewriteDFTPage(corruptPage)
        do {
            _ = try await reader.readState(from: candidate, budget: DFTDatabaseReadBudget(maximumDocumentByteCount: 1))
            Issue.record("DFT payload exceeded cumulative byte admission.")
        } catch DFTDatabaseReadError.documentByteBudgetExceeded {}
        corruptPage = originalPage
        corruptPage.documentByteCount -= 1
        try await containers.rewriteDFTPage(corruptPage)
        do {
            _ = try await reader.readState(from: candidate, budget: exactBudget)
            Issue.record("DFT bytes did not match the complete payload.")
        } catch DFTDatabaseReadError.byteCountMismatch {}
        corruptPage = originalPage
        corruptPage.payload = ByteString(repeating: 0, count: originalPage.payload.count)
        try await containers.rewriteDFTPage(corruptPage)
        do {
            _ = try await reader.readState(from: candidate, budget: exactBudget)
            Issue.record("DFT payload corruption passed its exact root.")
        } catch DFTDatabaseReadError.facetRootMismatch {}
        corruptPage = originalPage
        corruptPage.ordinal = 1
        try await containers.rewriteDFTPage(corruptPage)
        do {
            _ = try await reader.readState(from: candidate, budget: exactBudget)
            Issue.record("Noncontiguous DFT pages were accepted.")
        } catch DFTDatabaseReadError.nonContiguousPages {}
        try await containers.rewriteDFTPage(originalPage)
        #expect(await candidate.close() == .closed)
        var changedGate = inputs.gate
        changedGate.modules[0].nets[0].name = "changed-clk"
        let changedLogic = try await publish(.logic(.gate(changedGate, sourceRTL:
            LogicDatabaseFacetSourceBinding(sourceRevision: dftReceipt.candidateRevision, sourceFacet: .rtl, sourceRootDigest: rtlRoot))),
            at: dftReceipt.candidateRevision, operation: "change-gate", handle: handle)
        let changedLibrary = try StandardCellLibraryState(libraryID: "fixture-library", pdk: inputs.pdk,
            sourcePDK: PDKDatabaseFacetSourceBinding(sourceRevision: dftReceipt.candidateRevision, sourceRootDigest: pdkRoot),
            views: inputs.views, metadata: ["change": "library"])
        let libraryChange = try await publish(.library(changedLibrary), at: dftReceipt.candidateRevision,
            operation: "change-library", handle: handle)
        let timingChange = try await publish(.timing(timing(at: dftReceipt.candidateRevision, metadata: ["change": "timing"])),
            at: dftReceipt.candidateRevision, operation: "change-timing", handle: handle)
        for (receipt, dependency) in [(changedLogic, DFTFacetInvalidation.Dependency.logic),
                                     (libraryChange, .standardCellLibrary), (timingChange, .timing)] {
            let staleSnapshot = try await handle.openSnapshot(at: receipt.candidateRevision)
            defer { _ = await staleSnapshot.close() }
            let stale = try await reader.readState(from: staleSnapshot, budget: exactBudget)
            #expect(stale.dft == admitted && stale.invalidation?.dependency == dependency && !stale.isSemanticallyCurrent)
            #expect(stale.invalidation?.observedRevision == receipt.candidateRevision)
            #expect(await staleSnapshot.close() == .closed)
        }
        #expect(try await handle.resolve(.named(.main)) == handle.genesisRevision)
        let retainOperation = try DesignDatabaseOperationID(rawValue: "retain-dft")
        let claimID = try DesignRevisionRetentionID(rawValue: "exact-dft-input")
        let reason = try DesignRevisionRetentionReason(rawValue: "domain-input")
        let retention = DesignRevisionRetentionRequest(operationID: retainOperation, claimID: claimID,
            revision: dftReceipt.candidateRevision, reason: reason, evidenceDigest: document.facetRootDigest,
            requestDigest: try DesignRevisionRetentionDigest.retainingRequest(operationID: retainOperation,
                claimID: claimID, revision: dftReceipt.candidateRevision, reason: reason,
                evidenceDigest: document.facetRootDigest, using: SHA256ContentDigester()))
        guard case .applied = try await handle.retain(retention) else { throw DFTRuntimeTestError.expectedCommit }
        #expect(await handle.close() == .closed)
        #expect(await provider.close() == .closed)
        let reopenedProvider = DesignDatabaseRuntimeProvider(registration: registration,
            containerProvider: containers, authorizationSubjectScopeID: scope,
            creationRequestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read]), authorizer: authorizer)
        let reopened = try await reopenedProvider.open(DesignDatabaseOpenRequest(locator: locator,
            expectedDatabaseID: databaseID, requiredFeatureCapabilities: capabilities,
            requestedAuthorization: DesignDatabaseAuthorizationGrantSet([.read])))
        defer {
            _ = await reopened.close()
            _ = await reopenedProvider.close()
        }
        let retained = try #require(await reopened.currentRetentionClaim(claimID: claimID))
        #expect(retained.revision == dftReceipt.candidateRevision && retained.ownerSubjectScopeID == scope)
        #expect(retained.generation == 1 && retained.state == .active)
        let retainedSnapshot = try await reopened.openSnapshot(at: retained.revision)
        defer { _ = await retainedSnapshot.close() }
        #expect(try await reader.readState(from: retainedSnapshot, budget: exactBudget) == current)
        #expect(await retainedSnapshot.close() == .closed)
        await authorizer.setReadAllowed(false)
        do {
            _ = try await reopened.openSnapshot(at: retained.revision)
            Issue.record("Revoked DFT read admission opened a new snapshot.")
        } catch DesignDatabaseError.unauthorized {}
        #expect(await reopened.close() == .closed)
        #expect(await reopenedProvider.close() == .closed)
    }

    private func plan(_ mutation: DFTRuntimeMutation, at revision: DesignRevisionReference,
        handle: any DesignDatabaseHandle) async throws -> DesignMutationPlan {
        let snapshot = try await handle.openSnapshot(at: revision)
        defer { #expect(await snapshot.close() == .closed) }
        return try await mutation.compile(at: snapshot)
    }

    private func submission(_ plan: DesignMutationPlan, operation: String) throws -> DesignCommitSubmission {
        let operationID = try DesignDatabaseOperationID(rawValue: operation)
        return DesignCommitSubmission(operationID: operationID, plan: plan,
            requestDigest: try DesignMutationPlanDigest.request(operationID: operationID,
                planDigest: plan.planDigest, using: SHA256ContentDigester()))
    }

    private func publish(_ mutation: DFTRuntimeMutation, at revision: DesignRevisionReference,
        operation: String, handle: any DesignDatabaseHandle) async throws -> DesignCommitReceipt {
        let result = try await handle.submit(submission(plan(mutation, at: revision, handle: handle), operation: operation))
        guard case .committed(let receipt) = result else { throw DFTRuntimeTestError.unexpectedCommitResult(result) }
        return receipt
    }

    private func expectRefusal(_ mutation: DFTRuntimeMutation, at revision: DesignRevisionReference,
        operation: String, code: String, handle: any DesignDatabaseHandle) async throws {
        let request = try await submission(plan(mutation, at: revision, handle: handle), operation: operation)
        guard case .rejected(let rejection) = try await handle.submit(request),
              case .validationFailed(let diagnostics, _) = rejection.reason else { throw DFTRuntimeTestError.expectedRejection }
        #expect(diagnostics.contains { $0.code.rawValue == code })
        #expect(try await handle.commitStatus(operation: rejection.operation, requestDigest: request.requestDigest) == .rejected(rejection))
    }

    private func root(_ facet: DesignFacetID, in receipt: DesignCommitReceipt) throws -> ContentDigest {
        guard let root = receipt.facetRoots.first(where: { $0.facetID == facet })?.digest else { throw DFTRuntimeTestError.expectedRoot }
        return root
    }
}
