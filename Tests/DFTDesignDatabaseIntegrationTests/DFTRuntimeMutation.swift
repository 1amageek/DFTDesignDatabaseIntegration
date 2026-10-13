import CircuiteFoundation
import DesignDatabaseCore
import LogicDesignDatabaseSchema
import PDKDesignDatabaseSchema
import StandardCellLibraryDesignDatabaseSchema
import TimingDesignDatabaseSchema
import DFTDesignDatabaseSchema

/// Uses each domain's public compiler against one live exact base snapshot.
enum DFTRuntimeMutation: Sendable {
    case pdk(PDKDatabaseProcessState)
    case library(StandardCellLibraryState)
    case logic(LogicDatabaseImport)
    case timing(TimingDatabaseState)
    case dft(DFTDatabaseState)

    func compile(at snapshot: any DesignReadSnapshot) async throws -> DesignMutationPlan {
        switch self {
        case .pdk(let state):
            return try PDKDatabaseMutationPlanCompiler().compile(state,
                segmentID: DesignMutationPlanSegmentID(rawValue: "pdk"), databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision, designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: state.manifestArtifact.digest)
        case .library(let state):
            return try StandardCellLibraryMutationPlanCompiler().compile(state,
                segmentID: DesignMutationPlanSegmentID(rawValue: "library"), databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision, designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: state.sourcePDK.sourceRootDigest)
        case .timing(let state):
            return try TimingDatabaseMutationPlanCompiler().compile(state,
                segmentID: DesignMutationPlanSegmentID(rawValue: "timing"), databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision, designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: state.designArtifact.digest)
        case .dft(let state):
            return try DFTDatabaseMutationPlanCompiler().compile(state,
                segmentID: DesignMutationPlanSegmentID(rawValue: "dft"), databaseID: snapshot.revision.databaseID,
                baseRevision: snapshot.revision, designSchemaBundleDigest: snapshot.designSchemaBundleDigest,
                dependencyRootDigest: snapshot.dependencyRootDigest,
                semanticDependencyGraphDigest: snapshot.semanticDependencyGraphDigest,
                sourceEvidenceDigest: state.sourceArtifact.digest)
        case .logic(let value):
            return try await LogicDatabaseMutationPlanCompiler().compile(value,
                segmentID: DesignMutationPlanSegmentID(rawValue: "logic"), baseSnapshot: snapshot,
                sourceEvidenceDigest: LogicDatabaseCanonicalDocument(importValue: value).facetRootDigest)
        }
    }
}
