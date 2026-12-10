import Foundation
import RekorderCore

let result = RekorderCommand.run(Array(CommandLine.arguments.dropFirst()))
if !result.output.isEmpty {
    print(result.output)
}
if !result.errorOutput.isEmpty {
    FileHandle.standardError.write(Data((result.errorOutput + "\n").utf8))
}
exit(result.exitCode)
