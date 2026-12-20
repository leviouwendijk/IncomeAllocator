import Foundation
import Frame
import IO
import Primitives
import Readers
import Roots

public enum AllocationPlansError: Error, LocalizedError, CustomStringConvertible, Sendable, Equatable {
    case empty
    case duplicatePlan(String)
    case unknownDefault(String, plans: [String])

    /// The sentence, also where a decoder quotes the error.
    public var description: String { errorDescription ?? "" }

    public var errorDescription: String? {
        switch self {
        case .empty:
            return "Declare at least one plan"
        case .duplicatePlan(let name):
            return "More than one plan is called '\(name)'"
        case .unknownDefault(let name, let plans):
            return "The default plan '\(name)' is not one of the plans: \(plans.joined(separator: ", "))"
        }
    }
}

public enum AllocationPlansFileError: Error, LocalizedError, Sendable, Equatable {
    case missing(URL)
    case missingBinding(URL)
    case invalid([String])

    public var errorDescription: String? {
        switch self {
        case .missing(let file):
            return """
            No plans yet. Write them in \(file.path), for example:

            \(AllocationPlans.example)
            """
        case .missingBinding(let file):
            return "\(file.path) must declare `let plans: Plans`"
        case .invalid(let problems):
            return problems.joined(separator: "\n")
        }
    }
}

/// The plans of whoever runs this: `.config/income/plans.frame`, never in code.
///
/// Plans keep the order they are written in. `default` names the one used when none is
/// chosen; without it that is the first.
public struct AllocationPlans: CodableInvariant, Sendable, Hashable {
    public struct Raw: Sendable, Hashable, Codable {
        public var `default`: String?
        public var plans: [AllocationPlan]

        public init(
            default: String? = nil,
            plans: [AllocationPlan]
        ) {
            self.default = `default`
            self.plans = plans
        }
    }

    public typealias Error = AllocationPlansError

    public let raw: Raw
    /// The plan used when none is chosen.
    public let standard: AllocationPlan

    public init(
        _ raw: Raw
    ) throws(AllocationPlansError) {
        guard let first = raw.plans.first else {
            throw .empty
        }
        var seen: Set<String> = []
        for plan in raw.plans {
            guard seen.insert(Account.key(plan.name)).inserted else {
                throw .duplicatePlan(plan.name)
            }
        }
        if let name = raw.default {
            guard let plan = Self.find(name, in: raw.plans) else {
                throw .unknownDefault(name, plans: raw.plans.map(\.name))
            }
            self.standard = plan
        } else {
            self.standard = first
        }
        self.raw = raw
    }

    public var plans: [AllocationPlan] { raw.plans }

    /// Found by loose name: `Two-Pots` finds `two pots`.
    public func named(
        _ name: String
    ) -> AllocationPlan? {
        Self.find(name, in: plans)
    }

    private static func find(
        _ name: String,
        in plans: [AllocationPlan]
    ) -> AllocationPlan? {
        let key = Account.key(name)
        return plans.first { Account.key($0.name) == key }
    }
}

// MARK: - plans.frame

public extension AllocationPlans {
    static let location = RootLocation.config("income")
    static let fileName = "plans.frame"

    /// What `import Income;` makes nameable.
    static let environment = Frame.Environment([
        Frame.Module("Income", types: [
            .decodable(AllocationPlans.self, named: "Plans"),
        ]),
    ])

    static let example = """
    import Income;

    let plans: Plans = .{
        .default = "simple",
        .plans = [
            .{
                .name = "simple",
                .allocations = [
                    .{ .account = "Rent", .share = .fixed(800) },
                    .{ .account = "Savings", .share = .of_income(10), .floor = 100 },
                    .{ .account = "Groceries", .share = .of_remainder(50), .cap = 400 },
                    .{ .account = "Spending", .share = .remainder },
                ],
            },
        ],
    };
    """

    /// The plans in the first root that has the file, home first.
    static func load(
        roots: RootSet = Roots.load()
    ) throws -> AllocationPlans {
        for (_, directory) in roots.existing(location) {
            let file = directory.appendingPathComponent(fileName)
            if FileSystem.default.exists(file) {
                return try parse(TextFileReader(file).read().text, file: file)
            }
        }
        throw AllocationPlansFileError.missing(
            roots.privateRoot.url(location).appendingPathComponent(fileName)
        )
    }

    /// Mistakes are reported with the file, line and column they are at.
    static func parse(
        _ source: String,
        file: URL
    ) throws -> AllocationPlans {
        let document = try Frame.parse(source, filePath: file.path)
        let problems = Frame.problems(in: document, environment: environment)
        guard problems.isEmpty else {
            throw AllocationPlansFileError.invalid(
                problems.map { "\(file.path):\($0.located(in: source).description)" }
            )
        }
        guard document.binding(named: "plans")?.type?.components.last == "Plans" else {
            throw AllocationPlansFileError.missingBinding(file)
        }
        return try document.decode(AllocationPlans.self, binding: "plans")
    }
}
