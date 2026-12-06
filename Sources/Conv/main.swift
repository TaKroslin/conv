import Foundation

// 无头调用优先（--convert / --targets / --list / --version）
if let invocation = CLIMode.parse(CommandLine.arguments) {
    exit(CLIMode.run(invocation) ? 0 : 1)
}

ConvApp.main()
