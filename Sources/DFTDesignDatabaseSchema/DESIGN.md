# DFT Database Schema

## Purpose and Scope
Parent: [Package](../../DESIGN.md). No children. Own canonical scan-plan,
optional realized-scan, ATPG policy and BIST values, source bindings, codec,
immutable pages, mutation plans and existing DFT result import planning.

## Responsibilities and Boundaries
Retain canonical DFTCore data and input content identities. DFTCore owns domain
validation, scan/ATPG/BIST algorithms and execution results. DesignDatabase owns
persistent identity, storage and publication. Stored state is not functional proof.

## Related Designs
| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [Package](../../DESIGN.md) | parent | Host integration | Composes modules | No portable dependency reversal |
| [Runtime](../DFTDesignDatabaseRuntimeAdapter/DESIGN.md) | used by | Codec/pages/plans | Publishes canonical state | Preserve exact roots |
| [DFTCore](../../../DFTEngine/Sources/DFTCore/DESIGN.md) | depends on | Canonical validator and result values | Owns DFT meanings | No coverage/pattern proof from data |
| [Logic](../../../LogicDesignDatabaseIntegration/Sources/LogicDesignDatabaseSchema/DESIGN.md) | depends on | Exact gate binding | Logical source | Draft facet is not actual-cell proof |
| [Library](../../../StandardCellLibraryDesignDatabaseIntegration/Sources/StandardCellLibraryDesignDatabaseSchema/DESIGN.md) | depends on | Exact library binding | Cell source | Lower owns PDK compatibility |
| [Timing](../../../TimingDesignDatabaseIntegration/Sources/TimingDesignDatabaseSchema/DESIGN.md) | depends on | Optional exact timing binding | Timing source | Persisted data is not STA qualification |

## Architecture
```text
DFTCore values + exact gate/library/optional-timing bindings
    -> canonical codec -> immutable pages -> one-database plan
DFT result -> existing import planner -> canonical plan (no execution proof added)
```

## Contracts and Invariants
Existing v1 state requires dependencies at one exact revision, gate facet, input
JSON constraint identity, DFTCore-valid canonical scan totals/ordering and policies.
ATPG policy cannot become canonical before realized scan. Unsuccessful DFT result
cannot produce an import plan. An accepted canonical plan does not establish scan
execution, fault coverage, pattern success or functional correctness. Persisted
models, registration/binding identities and 64-KiB page layout remain unchanged.

## Verification and Change Impact
[Schema tests](../../Tests/DFTDesignDatabaseIntegrationTests/DFTDatabaseSchemaTests.swift)
own canonical roundtrip, invalid totals, policy-before-realization refusal and
result import status admission. Runtime tests own persisted exact dependencies.
Changes require Physical/Host consumer checks; numerical/functional proof remains
owned by DFTEngine and does not follow from a stored result status.
