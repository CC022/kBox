import Foundation

enum DatasetError: LocalizedError, Equatable {
    case missingResource(String)
    case unreadable(String)
    case invalid(String)

    var errorDescription: String? {
        switch self {
        case .missingResource(let name): "app 里没有找到 \(name)。"
        case .unreadable(let reason): "数据文件无法读取：\(reason)"
        case .invalid(let reason): "数据文件格式有误：\(reason)"
        }
    }
}

/// Reads the bundled SB9 data set (Resources/sb9-projects.json).
enum DatasetLoader {
    static let resourceName = "sb9-projects"

    /// A JSON file bundled in Resources/.
    static func resourceURL(_ name: String, in bundle: Bundle = .module) -> URL? {
        bundle.url(forResource: name, withExtension: "json")
    }

    static func loadBundled(from bundle: Bundle = .module) throws -> Dataset {
        guard let url = resourceURL(resourceName, in: bundle) else {
            throw DatasetError.missingResource("\(resourceName).json")
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw DatasetError.unreadable(error.localizedDescription)
        }
        return try decode(data)
    }

    static func decode(_ data: Data) throws -> Dataset {
        do {
            return try JSONDecoder().decode(Dataset.self, from: data)
        } catch let error as DecodingError {
            throw DatasetError.invalid(describe(error))
        } catch {
            throw DatasetError.invalid(error.localizedDescription)
        }
    }

    /// One readable line, e.g. `projects[3].status：…`.
    static func describe(_ error: DecodingError) -> String {
        switch error {
        case .keyNotFound(let key, let context):
            "\(path(context.codingPath + [key]))：缺少这个字段"
        case .valueNotFound(_, let context):
            "\(path(context.codingPath))：不能为空"
        case .typeMismatch(_, let context):
            "\(path(context.codingPath))：类型不对（\(context.debugDescription)）"
        case .dataCorrupted(let context):
            context.codingPath.isEmpty
                ? "不是有效的 JSON（\(context.debugDescription)）"
                : "\(path(context.codingPath))：\(context.debugDescription)"
        @unknown default:
            error.localizedDescription
        }
    }

    private static func path(_ keys: [CodingKey]) -> String {
        guard !keys.isEmpty else { return "根节点" }
        var text = ""
        for key in keys {
            if let index = key.intValue {
                text += "[\(index)]"
            } else {
                text += text.isEmpty ? key.stringValue : ".\(key.stringValue)"
            }
        }
        return text
    }
}
