import CircuiteFoundation
import CircuiteFoundationFoundation
import Foundation
import LogicIR
import PDKCore
import PDKDesignDatabaseSchema
import PDKStandardViews
import StandardCellLibraryDesignDatabaseSchema
import TimingCore
import DFTCore

/// Typed source fixtures exercise public admission without qualifying external files or STA.
struct DFTRuntimeInputs: Sendable {
    let pdk: PDKDatabaseProcessState
    let views: [StandardCellLibraryView]
    let designArtifact: ArtifactReference
    let constraintArtifact: ArtifactReference
    let rtl: RTLDesign
    let gate: GateDesign
    let design: TimingDesign
    let constraints: TimingConstraintSet
    let libraries: [TimingLibrary]
    let scanPlan: DFTScanPlan
    let scanArtifact: ArtifactReference

    init() throws {
        let formats: [(String, PDKAssetRole, ArtifactKind, ArtifactFormat)] = [
            ("lef", .lef, .technology, .lef), ("gds", .gdsii, .layout, .gdsii),
            ("spice", .spice, .model, .spice), ("liberty", .liberty, .model, .liberty),
        ]
        let manifest = PDKManifest(processID: "fixture-process", version: "1.0.0",
            assets: formats.map { id, role, kind, format in
                PDKAssetReference(assetID: id, role: role, path: "\(id).\(format.rawValue)",
                    kind: kind, format: format, cornerIDs: id == "spice" || id == "liberty" ? ["tt"] : [])
            },
            layers: [PDKLayerDefinition(layerID: "metal1", name: "M1", number: 10,
                purpose: .metal, isRoutingLayer: true)],
            devices: [PDKDeviceDefinition(deviceID: "nmos", modelName: "nmos_model",
                terminals: [PDKDeviceTerminal(name: "D", role: .output, order: 0)])],
            corners: [PDKCornerDefinition(cornerID: "tt", pvt: PDKPVTCondition(
                process: PDKProcessCorner(name: "tt", nominal: true), voltage: 1.8,
                temperatureCelsius: 25), assetIDs: ["spice", "liberty"])],
            crossViewMappings: [
                PDKCrossViewMapping(mappingID: "lef-map", view: .lef, assetID: "lef", deviceIDs: ["nmos"]),
                PDKCrossViewMapping(mappingID: "gds-map", view: .gdsii, assetID: "gds", layerIDs: ["metal1"]),
                PDKCrossViewMapping(mappingID: "spice-map", view: .spice, assetID: "spice", deviceIDs: ["nmos"], cornerIDs: ["tt"]),
                PDKCrossViewMapping(mappingID: "liberty-map", view: .liberty, assetID: "liberty", deviceIDs: ["nmos"], cornerIDs: ["tt"]),
            ])
        var artifacts: [String: ArtifactReference] = [:]
        for (index, item) in formats.enumerated() {
            artifacts[item.0] = try Self.artifact(String(format: "%02x", index + 16),
                kind: "pdk.\(item.2.rawValue)", format: item.3)
        }
        pdk = try PDKDatabaseProcessState(manifest: manifest,
            manifestArtifact: Self.artifact("0f", kind: "pdk.technology", format: .json), assetArtifacts: artifacts)
        views = try formats.map { id, _, _, format in
            guard let standardFormat = PDKStandardViewFormat(rawValue: format.rawValue),
                  let artifact = artifacts[id] else { throw DFTRuntimeTestError.expectedRoot }
            return try StandardCellLibraryView(assetID: id, inspection: PDKStandardViewIR(
                format: standardFormat,
                source: ArtifactLocator(location: ArtifactLocation(workspaceRelativePath: "views/\(id).\(format.rawValue)"),
                    role: .input, kind: artifact.descriptor.kind, format: format),
                sourceArtifact: artifact, libraryName: "fixture-library",
                layerNames: id == "lef" ? ["M1"] : [], physicalLayerNumbers: id == "gds" ? [10] : [],
                cellNames: id == "lef" || id == "liberty" ? ["nmos"] : [],
                modelNames: id == "spice" ? ["nmos_model"] : [],
                cornerNames: id == "spice" || id == "liberty" ? ["tt"] : [],
                libertyCells: id == "liberty" ? [PDKLibertyCell(name: "nmos", pinNames: ["D"], area: 1)] : [],
                elementCount: 1))
        }
        designArtifact = try Self.artifact("5e", kind: "netlist", format: .verilog)
        constraintArtifact = try Self.artifact("6f", kind: "constraints", format: .sdc)
        let ports = [RTLPort(id: "clk-port", name: "clk", direction: .input),
                     RTLPort(id: "out-port", name: "n1", direction: .output)]
        rtl = RTLDesign(topModuleName: "top", modules: [RTLModule(id: "rtl-top", name: "top", ports: ports)])
        gate = GateDesign(topModuleName: "top", modules: [GateModule(id: "gate-top", name: "top", ports: ports,
            portBindings: [GatePortBinding(portID: "clk-port", netID: "clk-net"),
                           GatePortBinding(portID: "out-port", netID: "out-net")],
            nets: [GateNet(id: "clk-net", name: "clk"), GateNet(id: "out-net", name: "n1")])])
        design = TimingDesign(topDesignName: "top",
            ports: [.init(name: "clk", direction: .input, clock: "clk"), .init(name: "n1", direction: .output)],
            instances: [], nets: [.init(name: "clk"), .init(name: "n1")])
        constraints = TimingConstraintSet(clocks: [.init(name: "clk", source: "clk", period: 1e-9)])
        libraries = [TimingLibrary(name: "fixture-library")]
        scanArtifact = try Self.artifact("70", kind: "constraints", format: .json)
        scanPlan = DFTScanPlan(architecture: DFTScanArchitecture(name: "top-scan",
            clocks: [DFTScanClock(id: "scan-clock", signalName: "clk", periodNanoseconds: 10)],
            domains: [DFTScanDomain(id: "domain", clockID: "scan-clock", chainCount: 1, estimatedElementCount: 2)],
            scanEnableSignal: "scan_enable", testModeSignal: "test_mode"),
            chains: [DFTScanChain(id: "chain", domainID: "domain", index: 0, estimatedElementCount: 2,
                scanInSignal: "scan_in", scanOutSignal: "scan_out")],
            totalEstimatedElementCount: 2, maximumEstimatedChainLength: 2)
    }

    static func artifact(_ byte: String, kind: String, format: ArtifactFormat) throws -> ArtifactReference {
        try ArtifactReference(digest: ContentDigest(algorithm: .sha256,
            hexadecimalValue: String(repeating: byte, count: 32)), byteCount: 100,
            descriptor: ArtifactDescriptor(role: .input, kind: ArtifactKind(rawValue: kind), format: format))
    }
}
