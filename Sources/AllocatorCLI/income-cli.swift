import Arguments
import Foundation
import Income
import Terminal

@main
struct IncomeCLIMain {
    static func main() async {
        await IncomeCommand.main(
            errorHandler: { error in
                print("error: ".ansi(.red, .bold) + error.localizedDescription)
                return 1
            }
        )
    }
}

enum IncomeCommand: ArgumentCommand {
    static let name = "income"

    static let children: [ArgumentCommandType] = [
        AllocateCommand.self,
        PresetsCommand.self,
        ProjectCommand.self,
        CompoundCommand.self,
        LoanCommand.self,
    ]
}

enum IncomeCLIError: Error, LocalizedError {
    case missingIncome
    case unknownPreset(String, plans: AllocationPlans)
    case unknownAccount(Account, plan: AllocationPlan)

    var errorDescription: String? {
        switch self {
        case .missingIncome:
            return "Pass an income, e.g. `income allocate 2500`"
        case .unknownPreset(let name, let plans):
            let names = plans.plans.map(\.name).joined(separator: ", ")
            return "Unknown preset '\(name)'. Presets: \(names)"
        case .unknownAccount(let account, let plan):
            let names = plan.accounts.map(\.name).joined(separator: ", ")
            return "Preset '\(plan.name)' has no account '\(account)'. Accounts: \(names)"
        }
    }
}

// MARK: - argument values

struct AmountValue: ArgumentValue, ExpressibleByNilLiteral, Hashable {
    let value: Decimal?

    init(_ value: Decimal?) {
        self.value = value
    }

    init(nilLiteral: ()) {
        self.value = nil
    }

    static var parser: AnyArgumentValueParser<AmountValue> {
        .init { AmountValue(try IncomeInput.amount($0)) }
    }

    static var valueName: String { "amount" }

    static func raw(_ value: AmountValue) -> String {
        value.value.map { "\($0)" } ?? ""
    }

    func required() throws -> Decimal {
        guard let value else {
            throw IncomeCLIError.missingIncome
        }
        return value
    }
}

struct PercentValue: ArgumentValue, Hashable {
    let value: Decimal

    static var parser: AnyArgumentValueParser<PercentValue> {
        .init { PercentValue(value: try IncomeInput.percent($0)) }
    }

    static var valueName: String { "percent" }

    static func raw(_ value: PercentValue) -> String { "\(value.value)" }
}

struct CountValue: ArgumentValue, Hashable {
    let value: Int

    static var parser: AnyArgumentValueParser<CountValue> {
        .init { CountValue(value: try IncomeInput.count($0)) }
    }

    static var valueName: String { "count" }

    static func raw(_ value: CountValue) -> String { "\(value.value)" }
}

/// A plan's name, looked up in plans.frame when the command runs; nil is the default plan.
struct PlanValue: ArgumentValue, ExpressibleByNilLiteral, Hashable {
    let name: String?

    init(_ name: String?) {
        self.name = name
    }

    init(nilLiteral: ()) {
        self.name = nil
    }

    static var parser: AnyArgumentValueParser<PlanValue> {
        .init { PlanValue($0) }
    }

    static var valueName: String { "preset" }

    static func raw(_ value: PlanValue) -> String { value.name ?? "" }

    func plan() throws -> AllocationPlan {
        let plans = try AllocationPlans.load()
        guard let name else {
            return plans.standard
        }
        guard let plan = plans.named(name) else {
            throw IncomeCLIError.unknownPreset(name, plans: plans)
        }
        return plan
    }
}

struct AccountValue: ArgumentValue, Hashable {
    let account: Account

    static var parser: AnyArgumentValueParser<AccountValue> {
        .init { AccountValue(account: Account($0)) }
    }

    static var valueName: String { "account" }

    static func raw(_ value: AccountValue) -> String { value.account.name }

    /// The plan's own spelling of the account (`income-tax` → `Income Tax`).
    func resolved(in plan: AllocationPlan) throws -> Account {
        guard let allocation = plan.allocation(for: account) else {
            throw IncomeCLIError.unknownAccount(account, plan: plan)
        }
        return allocation.account
    }
}

struct TimingValue: ArgumentValue, Hashable {
    let timing: Compounding.Timing

    static var parser: AnyArgumentValueParser<TimingValue> {
        .init { text in
            guard let timing = Compounding.Timing(rawValue: text.lowercased()) else {
                throw ArgumentValueParseError.invalid_value(value: text, type: valueName)
            }
            return TimingValue(timing: timing)
        }
    }

    static var valueName: String { "beginning|end" }

    static func raw(_ value: TimingValue) -> String { value.timing.rawValue }
}

struct FundingValue: ArgumentValue, Hashable {
    let funding: LoanFunding

    static var parser: AnyArgumentValueParser<FundingValue> {
        .init { text in
            switch Account.key(text) {
            case "free", "freecashflow", "fcf", "after":
                return FundingValue(funding: .freeCashFlow)
            case "before", "beforeallocations", "first", "top":
                return FundingValue(funding: .beforeAllocations)
            default:
                throw ArgumentValueParseError.invalid_value(value: text, type: valueName)
            }
        }
    }

    static var valueName: String { "free|before" }

    static func raw(_ value: FundingValue) -> String {
        value.funding == .freeCashFlow ? "free" : "before"
    }
}
