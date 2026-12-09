import Foundation
import XCTest

@testable import CaptureCore

/// Change Parent destination order: children of the current parent, then
/// its siblings, then the reparent last-used route, then cache order, all
/// fed through File under's prefix/alias/substring buckets. File under's
/// own order hides inbox rows and pins the last-used non-inbox parent.
final class CaptureRefReparentOrderTests: XCTestCase {
    private func target(
        _ route: String,
        kind: String = "project",
        parent: String? = nil,
        aliases: [String] = []
    ) -> CaptureTarget {
        CaptureTarget(
            route: route,
            name: route,
            label: "\(route).md",
            kind: kind,
            relativePath: "\(route).md",
            projectNameAliases: aliases,
            parent: parent
        )
    }

    /// Cache order as Bob emits it: inbox, areas, projects, other kinds.
    private var targets: [CaptureTarget] {
        [
            target("mac_inbox", kind: "inbox"),
            target("dev", kind: "area", parent: "root"),
            target("health", kind: "area", parent: "root"),
            target("orphan_area", kind: "area"),
            target("bob", parent: "dev", aliases: ["bob-cli"]),
            target("sase", parent: "dev"),
            target("gym", parent: "health"),
            target("loose"),
            target("dev_notes", kind: "notebook", parent: "dev"),
            target("restaurants", kind: "record", parent: "dev"),
        ]
    }

    private func routes(_ targets: [CaptureTarget]) -> [String] {
        targets.map(\.route)
    }

    // MARK: - Decode

    func testOldTargetsWithoutParentDecodeAsNil() throws {
        let json = #"""
            {"ok":true,"targets":[{"route":"bob","name":"bob","label":"bob.md","kind":"project","relative_path":"bob.md"}]}
            """#
        let response = try JSONDecoder().decode(
            CaptureTargetsResponse.self, from: Data(json.utf8))
        XCTAssertNil(response.targets[0].parent)
    }

    func testNewTargetsDecodeParentAndRoundTrip() throws {
        let json = #"""
            {"ok":true,"targets":[{"route":"bob","name":"bob","label":"bob.md","kind":"project","relative_path":"bob.md","parent":"dev"}]}
            """#
        let response = try JSONDecoder().decode(
            CaptureTargetsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.targets[0].parent, "dev")
        let encoded = try JSONEncoder().encode(response.targets[0])
        let decoded = try JSONDecoder().decode(CaptureTarget.self, from: encoded)
        XCTAssertEqual(decoded, response.targets[0])
        XCTAssertTrue(String(decoding: encoded, as: UTF8.self).contains(#""parent":"dev""#))
    }

    func testMistypedParentDegradesToNilWithoutFailingTheDecode() throws {
        let json = #"""
            {"route":"bob","name":"bob","label":"bob.md","kind":"project","relative_path":"bob.md","parent":["dev"]}
            """#
        let decoded = try JSONDecoder().decode(CaptureTarget.self, from: Data(json.utf8))
        XCTAssertNil(decoded.parent)
        XCTAssertFalse(
            String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self).contains("parent"))
    }

    // MARK: - Hierarchy order

    func testChildrenThenSiblingsThenLastUsedThenCacheOrder() {
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: "dev", lastUsedRoute: "loose")
        XCTAssertEqual(
            routes(ordered),
            [
                // Direct child projects of dev.
                "bob", "sase",
                // Siblings sharing dev's own parent (root).
                "health",
                // Reparent last-used.
                "loose",
                // Remaining cache order, current parent included.
                "mac_inbox", "dev", "orphan_area", "gym",
            ])
    }

    func testOnlyEligibleKindsAppearAndRoutesNeverRepeat() {
        let duplicated = targets + [target("bob", parent: "dev")]
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            duplicated, currentParent: "dev", lastUsedRoute: "bob")
        XCTAssertEqual(Set(routes(ordered)).count, ordered.count)
        XCTAssertFalse(routes(ordered).contains("dev_notes"))
        XCTAssertFalse(routes(ordered).contains("restaurants"))
        XCTAssertEqual(routes(ordered).first, "bob")
    }

    func testChildBucketHoldsProjectsOnly() {
        let withChildArea = targets + [target("dev_area_child", kind: "area", parent: "dev")]
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            withChildArea, currentParent: "dev", lastUsedRoute: nil)
        XCTAssertEqual(Array(routes(ordered).prefix(3)), ["bob", "sase", "health"])
        XCTAssertTrue(routes(ordered).contains("dev_area_child"))
    }

    func testAProjectParentListsItsSiblingProjects() {
        // A reference under project bob: bob has no children; its siblings
        // share bob's parent (dev).
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: "bob", lastUsedRoute: nil)
        XCTAssertEqual(routes(ordered).first, "sase")
        XCTAssertEqual(routes(ordered).filter { $0 == "bob" }.count, 1)
    }

    func testAbsentParentsAreNeverSiblings() {
        // orphan_area and loose both lack a parent: neither ranks as the
        // other's sibling, so the order is last-used then cache order.
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: "orphan_area", lastUsedRoute: nil)
        XCTAssertEqual(
            routes(ordered),
            ["mac_inbox", "dev", "health", "orphan_area", "bob", "sase", "gym", "loose"])
    }

    func testMissingOrUnknownCurrentParentFallsBackToLastUsedThenCache() {
        for current in [nil, "", "   ", "no_such_route"] as [String?] {
            let ordered = CaptureRefFileUnder.reparentOrderedTargets(
                targets, currentParent: current, lastUsedRoute: "gym")
            XCTAssertEqual(routes(ordered).first, "gym", "current \(String(describing: current))")
            XCTAssertEqual(
                Array(routes(ordered).dropFirst()),
                ["mac_inbox", "dev", "health", "orphan_area", "bob", "sase", "loose"])
        }
    }

    func testCurrentParentMatchingFoldsCase() {
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: " Dev ", lastUsedRoute: nil)
        XCTAssertEqual(Array(routes(ordered).prefix(3)), ["bob", "sase", "health"])
    }

    func testUnknownLastUsedRouteIsSkipped() {
        let ordered = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: nil, lastUsedRoute: "dev_notes")
        XCTAssertEqual(routes(ordered).first, "mac_inbox")
    }

    func testFileUnderOrderIsUnchanged() {
        XCTAssertEqual(
            routes(CaptureRefFileUnder.orderedTargets(targets, lastUsedParent: "sase")),
            ["sase", "dev", "health", "orphan_area", "bob", "gym", "loose"])
    }

    // MARK: - Query ranking

    func testQueryKeepsHierarchyOrderInsideMatchBuckets() {
        // Every label ends in `.md`, so "d" matches all rows; only dev is a
        // canonical prefix match. The substring bucket keeps hierarchy order.
        let ranked = CaptureRefFileUnder.reparentRankedTargets(
            targets, query: "d", currentParent: "dev", lastUsedRoute: "loose")
        XCTAssertEqual(
            routes(ranked),
            ["dev", "bob", "sase", "health", "loose", "mac_inbox", "orphan_area", "gym"])
    }

    func testAliasPrefixRanksAfterCanonicalPrefix() {
        let ranked = CaptureRefFileUnder.reparentRankedTargets(
            targets + [target("bobsled", parent: "health")],
            query: "bob-",
            currentParent: "health",
            lastUsedRoute: nil
        )
        XCTAssertEqual(routes(ranked), ["bob"])
        let prefix = CaptureRefFileUnder.reparentRankedTargets(
            targets + [target("bobsled", parent: "health")],
            query: "bob",
            currentParent: "health",
            lastUsedRoute: nil
        )
        // Both are canonical prefix matches; hierarchy order (health's
        // child bobsled first) decides between them.
        XCTAssertEqual(routes(prefix), ["bobsled", "bob"])
    }

    func testLinearBucketsMatchTheFilterAndContainsDefinition() {
        // Reference implementation of the original quadratic buckets.
        func reference(_ targets: [CaptureTarget], _ query: String) -> [CaptureTarget] {
            let folded = query.lowercased()
            guard !folded.isEmpty else { return targets }
            let filtered = targets.filter {
                CaptureRefFileUnder.matches(target: $0, query: query)
            }
            let prefix = filtered.filter {
                $0.route.lowercased().hasPrefix(folded)
                    || $0.label.lowercased().hasPrefix(folded)
                    || $0.name.lowercased().hasPrefix(folded)
            }
            let alias = filtered.filter { target in
                !prefix.contains(target)
                    && target.projectNameAliases.contains { $0.lowercased().hasPrefix(folded) }
            }
            let rest = filtered.filter { !prefix.contains($0) && !alias.contains($0) }
            return prefix + alias + rest
        }
        let pool = targets + [targets[4], target("Bobby", aliases: ["dev-ops"])]
        for query in ["", "b", "B", "bob", "bob-", "dev", "d", "o", ".md", "zzz", "-"] {
            XCTAssertEqual(
                CaptureRefFileUnder.rankedSuppliedTargets(pool, query: query),
                reference(pool, query), "query \(query)")
        }
    }

    func testEmptyQueryKeepsReparentOrder() {
        XCTAssertEqual(
            CaptureRefFileUnder.reparentRankedTargets(
                targets, query: "", currentParent: "dev", lastUsedRoute: "loose"),
            CaptureRefFileUnder.reparentOrderedTargets(
                targets, currentParent: "dev", lastUsedRoute: "loose"))
    }

    func testRoutesStayStableAcrossRefreshes() {
        let first = CaptureRefFileUnder.reparentOrderedTargets(
            targets, currentParent: "dev", lastUsedRoute: nil)
        let refreshed = CaptureRefFileUnder.reparentOrderedTargets(
            targets.reversed(), currentParent: "dev", lastUsedRoute: nil)
        XCTAssertEqual(Set(routes(first)), Set(routes(refreshed)))
        XCTAssertEqual(Array(routes(refreshed).prefix(2)), ["sase", "bob"])
    }
}
