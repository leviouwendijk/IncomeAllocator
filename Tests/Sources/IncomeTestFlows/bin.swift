import TestFlows

@main
enum IncomeTestFlowsMain {
    static func main() async {
        await TestFlowCLI.run(IncomeTestFlowsSuite.suite)
    }
}

enum IncomeTestFlowsSuite {
    static let suite = TestSuite("income", title: "Income test flows", tests: [
        presetsFlow,
        distributionFlow,
        boundsFlow,
        planValidationFlow,
        projectionFlow,
        compoundingFlow,
        inputFlow,
        loanFlow,
    ])
}
