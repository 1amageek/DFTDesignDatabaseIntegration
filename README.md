# DFTDesignDatabaseIntegration

Host-only DesignDatabase integration for scan, ATPG/BIST design state, and exact
source bindings.

## Responsibility

| This package owns | This package does not own |
|---|---|
| `DFTDesignDatabaseSchema`: canonical DFT state, validation, source bindings, and paging | Scan insertion, ATPG, BIST, or coverage algorithms |
| `DFTDesignDatabaseRuntimeAdapter`: exact-base plan compilation and bounded snapshots | Workspace/provider composition |
| Exact RTL, gate, standard-cell, and timing binding admission | Raw execution, proof, or oracle evidence |
| Stale-binding rejection before candidate publication | Approval, promotion, or release policy |

ATPG, coverage, and proof results remain exact-revision evidence.

## Verification

```bash
swift build --build-tests -j 4 \
  -Xswiftc -Xfrontend -Xswiftc -disable-round-trip-debug-types
```
