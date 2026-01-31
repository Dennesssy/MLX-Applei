import MLXLLM
import Foundation

class ModelManager {
    let modelRegistry: [String: String] = [
        "glm": "/Users/denn/ML/glm-4.7-flash-4bit",
        "glm-flash": "/Users/denn/ML/glm-4.7-flash-4bit",
    ]

    func run(_ modelName: String, prompt: String) async throws -> String {
        guard let modelPath = modelRegistry[modelName] else {
            throw NSError(domain: "Model not found: \(modelName)", code: 1)
        }

        let config = ModelConfiguration(id: modelName, path: URL(fileURLWithPath: modelPath))
        let container = try await MLXModelFactory.shared.loadContainer(configuration: config)

        return try await container.perform { context in
            let input = UserInput(prompt: prompt)
            let prepared = try context.processor.prepare(input: input)
            let params = GenerateParameters()

            let output = try generate(
                input: prepared,
                parameters: params,
                context: context
            ) { tokens in
                print(tokens, terminator: "")
                fflush(stdout)
                return .more
            }

            return output.output
        }
    }

    func list() throws -> [String] {
        return Array(modelRegistry.keys)
    }
}
