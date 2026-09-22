import Foundation
import BranchSpaceCLICore

@main
struct BranchSpaceCLI {
    static func main() async {
        let arguments = Array(CommandLine.arguments.dropFirst())
        let code = await BranchSpaceCLICore.run(arguments: arguments, dependencies: .live())
        exit(code)
    }
}
