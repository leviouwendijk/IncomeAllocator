import Foundation
import Income
import Roots
import TestFlows

private func decimal(_ text: String) -> Decimal {
    Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))!
}

private func allocation(
    _ account: Account,
    _ share: Share,
    floor: Decimal? = nil,
    cap: Decimal? = nil
) throws -> Allocation {
    try Allocation(.init(account: account, share: share, floor: floor, cap: cap))
}

/// Plans made up for the tests, as plans.frame declares them.
let samplePlans = """
import Income;

let plans: Plans = .{
    .default = "full",
    .plans = [
        .{
            .name = "two pots",
            .allocations = [
                .{ .account = "Savings", .share = .of_income(50) },
                .{ .account = "Living Expenses", .share = .remainder },
            ],
        },
        .{
            .name = "full",
            .allocations = [
                .{ .account = "Savings", .share = .of_income(20) },
                .{ .account = "Income Tax", .share = .of_income(30.5) },
                .{ .account = "Charges", .share = .of_remainder(10) },
                .{ .account = "Housing Expenses", .share = .fixed(900), .floor = 100, .cap = 900 },
            ],
        },
    ],
};
"""

let sampleFile = URL(fileURLWithPath: "/sample/plans.frame")

/// Percentages only: leaves about 200 of 2500 free.
let percentages = try! AllocationPlan(
    .init(
        name: "percentages",
        allocations: [
            allocation(.savings, .ofIncome(percent: 20)),
            allocation(.incomeTax, .ofIncome(percent: 30)),
            allocation(.charges, .ofRemainder(percent: 10)),
            allocation(.housing, .ofIncome(percent: 37)),
        ]
    )
)

private func plan(_ allocations: [Allocation]) throws -> AllocationPlan {
    try AllocationPlan(.init(name: "test", allocations: allocations))
}

extension IncomeTestFlowsSuite {
    static var presetsFlow: TestFlow {
        TestFlow("presets", tags: ["income", "presets"]) {
            Step("plans.frame reads every kind of share, in order") {
                let plans = try AllocationPlans.parse(samplePlans, file: sampleFile)
                try Expect.equal(plans.plans.map(\.name), ["two pots", "full"], "file.order")
                try Expect.equal(plans.standard.name, "full", "file.default")
                try Expect.equal(
                    plans.standard.allocations.map(\.share),
                    [.ofIncome(percent: 20), .ofIncome(percent: decimal("30.5")), .ofRemainder(percent: 10), .fixed(900)],
                    "file.shares"
                )
                try Expect.equal(plans.standard.allocation(for: .housing)?.cap, 900, "file.cap")
                try Expect.equal(plans.plans[0].allocations[1].share, .remainder, "file.remainder")
                try Expect.equal(plans.named("Two-Pots")?.name, "two pots", "named.loose")
                try Expect.true(plans.named("nope") == nil, "named.unknown")
            }

            Step("the example in the missing-file message is a valid file") {
                let plans = try AllocationPlans.parse(AllocationPlans.example, file: sampleFile)
                try Expect.equal(plans.standard.name, "simple", "example.default")
            }

            Step("mistakes in plans.frame are reported where they are") {
                func problem(_ from: String, _ to: String) -> String? {
                    do {
                        _ = try AllocationPlans.parse(samplePlans.replacingOccurrences(of: from, with: to), file: sampleFile)
                        return nil
                    } catch {
                        return error.localizedDescription
                    }
                }
                let percent = problem(".of_income(20)", ".of_income(120)")
                try Expect.true(percent?.contains("within 0...100") == true, "percent names the rule, got \(percent ?? "no error")")
                try Expect.true(percent?.hasPrefix("/sample/plans.frame:") == true, "percent names the file, got \(percent ?? "no error")")
                try Expect.true(problem(".of_income(20)", ".of_incme(20)")?.contains(".of_income(percent)") == true, "share lists the forms")
                try Expect.true(problem(".default = \"full\"", ".default = \"half\"")?.contains("two pots, full") == true, "default lists the plans")
                try Expect.true(problem(".name = \"full\"", ".name = \"Two Pots\"") != nil, "duplicate plan")
                try Expect.true(problem(".cap = 900", ".cpa = 900")?.contains("cpa") == true, "unknown field")
                try Expect.true(problem("let plans: Plans", "let other: Plans")?.contains("let plans: Plans") == true, "missing binding")
            }

            Step("a missing file says where to write one") {
                let home = URL(fileURLWithPath: "/nonexistent-home", isDirectory: true)
                let roots = RootSet(file: home, roots: [Root(name: Root.privateName, directory: home, writable: false)], problems: [])
                do {
                    _ = try AllocationPlans.load(roots: roots)
                    try Expect.true(false, "a missing file is an error")
                } catch let error as AllocationPlansFileError {
                    try Expect.true(error.localizedDescription.contains("/nonexistent-home/.config/income/plans.frame"), "missing.path")
                }
            }

            Step("plans round-trip through JSON and decoding re-validates") {
                let data = try JSONEncoder().encode(percentages)
                let decoded = try JSONDecoder().decode(AllocationPlan.self, from: data)
                try Expect.equal(decoded, percentages, "codable.round-trip")

                let invalid = Data(#"{"account":"Savings","share":{"of_income":120}}"#.utf8)
                try Expect.throwsError("codable.invalid-percent") {
                    _ = try JSONDecoder().decode(Allocation.self, from: invalid)
                }
            }
        }
    }

    static var distributionFlow: TestFlow {
        TestFlow("distribution", tags: ["income", "distribution"]) {
            Step("a plan splits income and remainder shares in order") {
                let distribution = percentages.distribute(2500)
                try Expect.equal(distribution.amount(for: .savings), 500, "savings 20% of income")
                try Expect.equal(distribution.amount(for: .incomeTax), 750, "tax 30% of income")
                try Expect.equal(distribution.amount(for: .charges), 125, "charges 10% of remainder 1250")
                try Expect.equal(
                    distribution.distributed + distribution.unallocated,
                    2500,
                    "distributed + unallocated = income"
                )
                try Expect.equal(distribution.shortfall, 0, "percentages never fall short")
            }

            Step("fixed amounts take the amount, not income minus the amount") {
                let rent = try plan([allocation(.housing, .fixed(900))])
                let distribution = rent.distribute(2500)
                try Expect.equal(distribution.amount(for: .housing), 900, "fixed.amount")
                try Expect.equal(distribution.unallocated, 1600, "fixed.unallocated")
            }

            Step("allocations never exceed the income; the rest is shortfall") {
                let fixed = try plan([
                    allocation(.housing, .fixed(1000)),
                    allocation(.living, .fixed(800)),
                ])
                let distribution = fixed.distribute(1500)
                try Expect.equal(distribution.amount(for: .living), 500, "shortfall.clamped")
                try Expect.equal(distribution.shortfall, 300, "shortfall.total")
                try Expect.equal(distribution.unallocated, 0, "shortfall.unallocated")
            }

            Step("a remainder allocation takes what is left") {
                let rest = try plan([
                    allocation(.savings, .ofIncome(percent: 10)),
                    allocation(.living, .remainder),
                ])
                let distribution = rest.distribute(2000)
                try Expect.equal(distribution.amount(for: .living), 1800, "remainder.amount")
                try Expect.equal(distribution.unallocated, 0, "remainder.unallocated")
            }

            Step("missing accounts read as zero instead of crashing") {
                let distribution = try plan([allocation(.savings, .ofIncome(percent: 10))]).distribute(2500)
                try Expect.equal(distribution.amount(for: .charges), 0, "missing.amount")
                try Expect.equal(distribution.balance(of: .charges, after: 12), 0, "missing.balance")
                try Expect.true(distribution.periodsToReach(1000, in: .charges) == nil, "missing.periods")
            }

            Step("zero income distributes nothing") {
                let distribution = percentages.distribute(0)
                try Expect.equal(distribution.distributed, 0, "zero.distributed")
                try Expect.equal(distribution.percentDistributed, 0, "zero.percent")
            }
        }
    }

    static var boundsFlow: TestFlow {
        TestFlow("bounds", tags: ["income", "floor", "cap"]) {
            Step("floors and caps bound a percentage") {
                let bounded = try plan([
                    allocation(.savings, .ofIncome(percent: 10), floor: 300),
                    allocation(.purchases, .ofIncome(percent: 10), cap: 100),
                ])
                let distribution = bounded.distribute(2000)
                try Expect.equal(distribution.amount(for: .savings), 300, "floor.applies")
                try Expect.equal(distribution.amount(for: .purchases), 100, "cap.applies")
            }

            Step("minimum income covers fixed costs and floors") {
                let rent = try plan([
                    allocation(.savings, .ofIncome(percent: 20)),
                    allocation(.housing, .fixed(1000)),
                ])
                try Expect.equal(rent.minimumIncome(), 1250, "minimum.fixed")
                try Expect.equal(percentages.minimumIncome(), 0, "minimum.percentages")

                let impossible = try plan([allocation(.housing, .fixed(10))])
                try Expect.true(impossible.minimumIncome(limit: 5) == nil, "minimum.beyond-limit")
            }
        }
    }

    static var planValidationFlow: TestFlow {
        TestFlow("plan-validation", tags: ["income", "invariant"]) {
            Step("allocations reject impossible rules") {
                try Expect.throwsError("allocation.percent") {
                    _ = try allocation(.savings, .ofIncome(percent: 120))
                }
                try Expect.throwsError("allocation.negative-fixed") {
                    _ = try allocation(.savings, .fixed(-1))
                }
                try Expect.throwsError("allocation.floor-above-cap") {
                    _ = try allocation(.savings, .ofIncome(percent: 10), floor: 200, cap: 100)
                }
            }

            Step("plans reject duplicates, misplaced remainders and blank names") {
                try Expect.throwsError("plan.duplicate") {
                    _ = try plan([
                        allocation("Savings", .ofIncome(percent: 10)),
                        allocation("savings", .ofIncome(percent: 10)),
                    ])
                }
                try Expect.throwsError("plan.remainder-last") {
                    _ = try plan([
                        allocation(.living, .remainder),
                        allocation(.savings, .ofIncome(percent: 10)),
                    ])
                }
                try Expect.throwsError("plan.name") {
                    _ = try AllocationPlan(.init(name: "  ", allocations: []))
                }
            }
        }
    }

    static var projectionFlow: TestFlow {
        TestFlow("projection", tags: ["income", "projection"]) {
            Step("periods round up and handle edges") {
                try Expect.equal(Projection.periods(toReach: 1000, perPeriod: 300), 4, "periods.round-up")
                try Expect.equal(Projection.periods(toReach: 900, perPeriod: 300), 3, "periods.exact")
                try Expect.equal(Projection.periods(toReach: 100, perPeriod: 0, starting: 200), 0, "periods.already")
                try Expect.true(Projection.periods(toReach: 100, perPeriod: 0) == nil, "periods.never")
            }

            Step("balances and gross targets follow the distribution") {
                let distribution = percentages.distribute(2500)
                try Expect.equal(distribution.balance(of: .savings, after: 12), 6000, "balance.linear")
                try Expect.equal(distribution.balance(of: .savings, after: 2, starting: 100), 1100, "balance.starting")
                try Expect.equal(distribution.periodsToReachGross(1_000_000), 400, "gross.periods")
            }
        }
    }

    static var compoundingFlow: TestFlow {
        TestFlow("compounding", tags: ["income", "compounding"]) {
            Step("monthly compounding of a principal") {
                let result = Compounding(principal: 1000, annualRate: 12, years: 1).result()
                let expected = decimal("1126.825030132")
                let difference = abs(NSDecimalNumber(decimal: result.value - expected).doubleValue)
                try Expect.true(difference < 0.000001, "principal grows 1% a month, got \(result.value)")
            }

            Step("contributions and timing") {
                let end = Compounding(annualRate: 10, monthlyContribution: 100, years: 2, timing: .end).result()
                let beginning = Compounding(annualRate: 10, monthlyContribution: 100, years: 2, timing: .beginning).result()
                try Expect.equal(end.contributed, 2400, "contributed")
                try Expect.equal(end.years.count, 2, "one row per year")
                try Expect.true(beginning.value > end.value, "early contributions grow a month longer")
            }

            Step("zero years is the principal, not a trap") {
                let result = Compounding(principal: 500, annualRate: 10, years: 0).result()
                try Expect.equal(result.value, 500, "zero-years.value")
                try Expect.equal(result.gain, 0, "zero-years.gain")
            }
        }
    }

    static var inputFlow: TestFlow {
        TestFlow("input", tags: ["income", "input", "parsers"]) {
            Step("amounts, percentages and counts read as typed") {
                try Expect.equal(try IncomeInput.amount("2_500"), 2500, "amount.underscore")
                try Expect.equal(try IncomeInput.amount("€ 1.250,50"), decimal("1250.5"), "amount.euro")
                try Expect.equal(try IncomeInput.amount("2,5k"), 2500, "amount.magnitude")
                try Expect.equal(try IncomeInput.percent("35,5%"), decimal("35.5"), "percent.comma")
                try Expect.equal(try IncomeInput.count("12"), 12, "count.plain")
                try Expect.true(try IncomeInput.optional(" ", IncomeInput.amount) == nil, "optional.blank")
            }

            Step("invalid input is rejected") {
                try Expect.throwsError("amount.negative") { _ = try IncomeInput.amount("-5") }
                try Expect.throwsError("percent.range") { _ = try IncomeInput.percent("120") }
                try Expect.throwsError("count.fraction") { _ = try IncomeInput.count("1,5") }
                try Expect.throwsError("amount.text") { _ = try IncomeInput.amount("lots") }
            }
        }
    }
}
