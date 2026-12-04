import Foundation
import MLX
import MLXNN

final class MLXHandClassifier {
    private struct Model: Decodable {
        let formatVersion: Int
        let featureCount: Int
        let first: Layer
        let second: Layer
        let output: Layer
    }

    private struct Layer: Decodable {
        let weight: [[Float]]
        let bias: [Float]
    }

    enum ClassifierError: LocalizedError {
        case missingModel
        case invalidModel
        case validationFailed

        var errorDescription: String? {
            switch self {
            case .missingModel: "The hand gesture model is missing from the application bundle."
            case .invalidModel: "The hand gesture model has an unsupported format."
            case .validationFailed: "The MLX hand gesture model failed its GPU validation."
            }
        }
    }

    private let featureCount: Int
    private let first: Linear
    private let second: Linear
    private let output: Linear

    init() throws {
        guard let url = Bundle.main.url(forResource: "HandGestureModel", withExtension: "json") else {
            throw ClassifierError.missingModel
        }
        let model = try JSONDecoder().decode(Model.self, from: Data(contentsOf: url))
        guard model.formatVersion == 2, model.featureCount == 14 else {
            throw ClassifierError.invalidModel
        }
        featureCount = model.featureCount
        first = Linear(weight: MLXArray(model.first.weight), bias: MLXArray(model.first.bias))
        second = Linear(weight: MLXArray(model.second.weight), bias: MLXArray(model.second.bias))
        output = Linear(weight: MLXArray(model.output.weight), bias: MLXArray(model.output.bias))
        try validateOnGPU()
    }

    func classify(features: [Float]) throws -> HandProbabilities {
        guard features.count == featureCount else { throw ClassifierError.invalidModel }
        return try Device.withDefaultDevice(.gpu) {
            let input = MLXArray(features, [1, featureCount])
            let hidden = relu(first(input))
            let embedding = relu(second(hidden))
            let probabilities = softmax(output(embedding), axis: -1)
            return HandProbabilities(
                other: probabilities[0, 0].item(),
                openPalm: probabilities[0, 1].item(),
                raisedPalm: probabilities[0, 2].item(),
                fist: probabilities[0, 3].item()
            )
        }
    }

    private func validateOnGPU() throws {
        let raised = try classify(features: [
            0.65, 0.7, 0.72, 0.68,
            0.9, 0.92, 0.94, 0.9,
            0.55, 0.7, 0.7, 0.55, 0, 0.8
        ])
        let fist = try classify(features: [
            -0.8, -0.75, -0.82, -0.78,
            -0.4, -0.35, -0.45, -0.4,
            -0.4, 0.1, 0.25, 0.55, 0, 0.8
        ])
        guard raised.raisedPalm > 0.8, fist.fist > 0.8 else {
            throw ClassifierError.validationFailed
        }
        NSLog("SpatialDesk hand classifier validated on \(Device.gpu)")
    }
}
