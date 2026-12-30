import Foundation

public struct SemanticVersion: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public init?(string: String) {
        let cleaned = string
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
            .split(separator: "-").first
            .map(String.init) ?? ""

        let parts = cleaned.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        self.major = parts[0]
        self.minor = parts.count > 1 ? parts[1] : 0
        self.patch = parts.count > 2 ? parts[2] : 0
    }

    public var displayString: String {
        "\(major).\(minor).\(patch)"
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }
}

public struct GitHubReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let releaseURL: URL
    public let downloadURL: URL?
    public let releaseNotes: String

    public init(
        tagName: String,
        version: SemanticVersion,
        releaseURL: URL,
        downloadURL: URL?,
        releaseNotes: String
    ) {
        self.tagName = tagName
        self.version = version
        self.releaseURL = releaseURL
        self.downloadURL = downloadURL
        self.releaseNotes = releaseNotes
    }
}

public enum UpdateCheckState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(latestVersion: String)
    case updateAvailable(GitHubReleaseInfo)
    case failed(String)
}

public enum GitHubUpdateChecker {
    public static let defaultRepoOwner = "alexkme"
    public static let defaultRepoName = "center-noti"

    public static func latestReleaseAPIURL(
        owner: String = defaultRepoOwner,
        repo: String = defaultRepoName
    ) -> URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    public static func parseReleaseJSON(_ data: Data) throws -> GitHubReleaseInfo {
        struct AssetDTO: Decodable {
            let name: String
            let browser_download_url: String
        }
        struct ReleaseDTO: Decodable {
            let tag_name: String
            let html_url: String
            let body: String?
            let assets: [AssetDTO]?
        }

        let dto = try JSONDecoder().decode(ReleaseDTO.self, from: data)
        guard let version = SemanticVersion(string: dto.tag_name),
              let htmlURL = URL(string: dto.html_url) else {
            throw NSError(
                domain: "GitHubUpdateChecker",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "유효하지 않은 GitHub 릴리즈 형식입니다."]
            )
        }

        // Prefer .dmg installer, fall back to .zip archive.
        let dmgAsset = dto.assets?.first(where: { $0.name.lowercased().hasSuffix(".dmg") })
        let zipAsset = dto.assets?.first(where: { $0.name.lowercased().hasSuffix(".zip") })
        let preferredAsset = dmgAsset ?? zipAsset
        let downloadURL = preferredAsset.flatMap { URL(string: $0.browser_download_url) }

        return GitHubReleaseInfo(
            tagName: dto.tag_name,
            version: version,
            releaseURL: htmlURL,
            downloadURL: downloadURL,
            releaseNotes: dto.body ?? ""
        )
    }

    public static func checkForUpdates(
        currentVersionString: String,
        owner: String = defaultRepoOwner,
        repo: String = defaultRepoName
    ) async -> UpdateCheckState {
        guard let currentVersion = SemanticVersion(string: currentVersionString) else {
            return .failed("현재 버전 정보를 해석할 수 없습니다.")
        }

        var request = URLRequest(url: latestReleaseAPIURL(owner: owner, repo: repo))
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("CenterNoti/\(currentVersion.displayString)", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 10

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 404 {
                    return .upToDate(latestVersion: currentVersion.displayString)
                }
                guard (200..<300).contains(http.statusCode) else {
                    return .failed("GitHub 응답 오류 (HTTP \(http.statusCode))")
                }
            }
            let release = try parseReleaseJSON(data)
            if release.version > currentVersion {
                return .updateAvailable(release)
            } else {
                return .upToDate(latestVersion: release.version.displayString)
            }
        } catch {
            return .failed("업데이트 확인 실패: 네트워크 연결을 확인해 주세요.")
        }
    }
}
