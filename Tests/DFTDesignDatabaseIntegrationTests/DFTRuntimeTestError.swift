import DesignDatabaseCore

enum DFTRuntimeTestError: Error {
    case expectedCommit
    case expectedRoot
    case expectedRejection
    case unexpectedCommitResult(DesignCommitResult)
}
