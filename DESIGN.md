# DFT DesignDatabase Integration

## Purpose and Scope

Host-only package composing canonical DFT state with exact source facet bindings.
Parent: [LSI](../../DESIGN.md). Existing schema and runtime-adapter targets retain
their public responsibilities. Children: [Schema](Sources/DFTDesignDatabaseSchema/DESIGN.md),
[Runtime](Sources/DFTDesignDatabaseRuntimeAdapter/DESIGN.md).

## Responsibilities and Boundaries

The schema validates DFT state and exact logic, library and optional timing
bindings. The runtime adapter validates publication against exact base revision
and dependency roots. Domain engines own analysis; DesignDatabase owns storage.

## Related Designs

| Design | Relationship | Contract Used | Summary | Cautions |
|---|---|---|---|---|
| [LSI](../../DESIGN.md) | parent | Host-only domain integration | Package composition | Portable engines remain independent |
| [Timing integration](../TimingDesignDatabaseIntegration/DESIGN.md) | depends on | Exact timing facet source binding | Optional timing dependency | Use the exact revision adopted by the host |
| [DesignDatabase](../../Foundation/DesignDatabase/DESIGN.md) | depends on | Exact revision and candidate validation | Immutable publication | Source revisions and roots remain required |
| [Xcircuite](../../Platform/Xcircuite/DESIGN.md) | used by | Schema and runtime adapter products | Host composition | Revision requirements must resolve consistently |

## Architecture

```text
DFTCore + exact facet bindings -> DFTDesignDatabaseSchema
    -> DFTDesignDatabaseRuntimeAdapter -> DesignDatabase candidate validation
```

## Contracts and Invariants

Source bindings retain one exact base revision and exact facet roots.
[Package.swift](Package.swift) is the authority for the exact dependency closure
shared with Xcircuite. Adopted TimingEngine contracts include
[TimingCore strict source characterization](../../Products/TimingEngine/Sources/TimingCore/DESIGN.md).
Domain semantics remain owned by those dependencies; this package preserves its
canonical schema meanings while the [Runtime owner](Sources/DFTDesignDatabaseRuntimeAdapter/DESIGN.md)
defines bounded reads. Lower dependency behavior remains owned by its own design.

## Verification and Change Impact

The package manifest consumes the [CoreSpice host deployment contract](../../Products/CoreSpice/DESIGN.md#responsibilities-and-boundaries) through its exact dependency closure. Changes to that contract require resolution and affected host-product verification.

Manifest inspection checks every exact requirement before host resolution.
Xcircuite compiles and exercises the consumed products against that closure.
Existing schema/runtime behavioral tests own state admission and publication;
dependency source-contract changes require the corresponding composing host
verification and remain distinct from process qualification.

## Exact PDK Identity Dependency Adoption

[Package.swift](Package.swift) owns the exact revisions consumed by this package.
This adoption consumes the updated PDKCore product directly or transitively.
[Checked PDK identity values](../../Foundation/PDKKit/Sources/PDKCore/Identity/DESIGN.md)
and their immutable schema-2 representation remain owned by the lower contract.
Manifest discovery/exact loading remains owned by
[PDKDiscovery](../../Foundation/PDKKit/Sources/PDKDiscovery/ManifestLoading/DESIGN.md).
Transitive revisions must agree with the composing Xcircuite graph without overrides.
This dependency change preserves this package's domain implementation; lower
behavioral evidence and host identity/provenance tests establish the consumed
contract, not process qualification or unexecuted domain test coverage.

## Actual-Cell Host Contract Adoption

Exact current logic, DFT and timing integration revisions compose the retained canonical schema. This dependency adoption does not upgrade stored scan state into functional proof. Xcircuite verifies the composed host path.

## Final Dependency Floor Compatibility

[Package.swift](Package.swift) owns the final exact lower dependency selectors.
Canonical DFT and database source contracts remain unchanged. The existing public
SQLite `exactDependenciesPublicationAndBoundedReadLifecycle` method composes five
lower contributions and verifies exact source-root/revision correspondence,
optional Timing absence/presence, explicit invalidation, bounded live reads,
retained exact reopening and authorization. Existing schema/reader evidence remains
valid. This adoption changes no model, codec, facet or DFT/STA law; stored plans
and import status do not grant scan, ATPG, BIST or coverage execution proof.

The exact Logic and Timing database integration selectors now consume the lower
LogicEngine closure after retirement of its legacy logical representation and
CLI. Current LogicIR RTL/gate models and this package's schema, reader and source
bindings remain unchanged. The same public SQLite method verifies caller
compatibility with optional Timing absent and present; existing domain proofs
retain their original scope and are not expanded by this dependency adoption.
