import ArgumentParser
import MLXLLM
import Foundation

@main
struct AppleiCLI: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        abstract: "Ollama-like MLx inference server for Apple Silicon",
        subcommands: [RunCommand.self, ListCommand.self, ServeCommand.self],
        defaultSubcommand: RunCommand.self
    )
}

struct RunCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "run")
    @Argument var modelName: String
    @Argument var prompt: String?

    mutating func run() async throws {
        let modelManager = ModelManager()
        try await modelManager.run(modelName, prompt: prompt ?? "")
    }
}

struct ListCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "list")

    mutating func run() throws {
        let models = try ModelManager().list()
        for model in models {
            print(model)
        }
    }
}

struct ServeCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "serve")
    @Option var port: Int = 11007

    mutating func run() async throws {
        print("Server mode not yet implemented")
    }
}
