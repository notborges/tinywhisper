import Foundation

/// Where a model's original weights come from: a pinned Hugging Face revision and the SHA-256 of every file the
/// converter reads. The pins are the same as in fstt's download scripts.
struct ModelSource {
    struct File {
        let path: String
        let sha256: String
        let size: Int64
    }

    let repo: String
    let revision: String
    let files: [File]

    var size: Int64 { files.reduce(0) { $0 + $1.size } }
    func url(_ file: File) -> URL { URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(file.path)")! }
    /// Parakeet converts from its one .nemo file, the others from the checkpoint folder.
    var nemo: String? { files.first { $0.path.hasSuffix(".nemo") }?.path }
}

extension ModelFile {
    var source: ModelSource {
        switch self {
        case .cohere:
            ModelSource(repo: "CohereLabs/cohere-transcribe-2.0-nano", revision: "5c711e69110b7a9759876fe2e1ad4d831ab7bdc8", files: [
                .init(path: "model.safetensors", sha256: "4b59b6cec716eb988ac7e2e519293d42c5ddd6c615f58914849508f6d2bedc14", size: 912_147_414),
                .init(path: "config.json", sha256: "257e3681520efc671c34dc065cb04efdb93cb0688ace7654ea2662e5ee506d95", size: 1936),
                .init(path: "generation_config.json", sha256: "66f1c7bee7c16a0ec29b660a9c178693aa3aebc527b5b49491eae5485f947bf4", size: 250),
                .init(path: "processor_config.json", sha256: "c6b8badb39b4621af0348edf9c2fca088ff178d8b6e664933c5023ced493b773", size: 1187),
                .init(path: "tokenizer.json", sha256: "e1d0e811976d86979b8d4320d26b52c626b45588b1d9bb39846613bdb054fee5", size: 1_816_684),
            ])
        case .parakeetV3:
            ModelSource(repo: "nvidia/parakeet-tdt-0.6b-v3", revision: "541d1f99c6b0c3cd0b11a95167540bb8edefd82b", files: [
                .init(path: "parakeet-tdt-0.6b-v3.nemo", sha256: "3cbdc85877e668ca7b82d0d56770eb1fac76691f55d6b97545e8d61ca588d10d", size: 2_509_332_480),
            ])
        case .parakeet110m:
            ModelSource(repo: "nvidia/parakeet-tdt_ctc-110m", revision: "431a349f3051ab85c22b9b7a2741b5fe77065665", files: [
                .init(path: "parakeet-tdt_ctc-110m.nemo", sha256: "1e6b5c3bcaa390b479bd8112512ede515d2ef5b61495568f2c266d6d5e680c3a", size: 459_243_520),
            ])
        case .cleanup:
            ModelSource(repo: "superwhisper/s1-mini", revision: "88f6b15896c73bbb13a3b596e0afe8ea0d5150b4", files: [
                .init(path: "model.safetensors", sha256: "69d2057077ab4dc738aaaab75d2a8ffa141e3a09fb9d956198cfce46f381131a", size: 1_503_300_328),
                .init(path: "config.json", sha256: "660db3b73d788119c04535e48cf9be5f55bc3100841a718637ae695b442f27dd", size: 726),
                .init(path: "tokenizer.json", sha256: "aeb13307a71acd8fe81861d94ad54ab689df773318809eed3cbe794b4492dae4", size: 11_422_654),
            ])
        }
    }
}
