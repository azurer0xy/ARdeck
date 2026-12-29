// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Steam Web API credentials entered by the user at runtime.
/// They are stored on-device (UserDefaults/Keychain in the App layer) and are
/// never compiled into the repository.
public struct SteamCredentials: Codable, Equatable, Sendable {
    public var steamID64: String
    public var webAPIKey: String

    public init(steamID64: String, webAPIKey: String) {
        self.steamID64 = steamID64
        self.webAPIKey = webAPIKey
    }

    public var trimmed: SteamCredentials {
        SteamCredentials(
            steamID64: steamID64.trimmingCharacters(in: .whitespacesAndNewlines),
            webAPIKey: webAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// A SteamID64 is 17 decimal digits; a Web API key is 32 hex characters.
    public var isValid: Bool {
        let id = steamID64.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = webAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return id.count == 17 && id.allSatisfy(\.isNumber)
            && key.count == 32 && key.allSatisfy(\.isHexDigit)
    }
}

public struct SteamPlayer: Equatable, Sendable {
    public let steamID64: String
    public let personaName: String
    public let profileURL: URL?
    public let avatarURL: URL?

    public init(steamID64: String, personaName: String, profileURL: URL? = nil, avatarURL: URL? = nil) {
        self.steamID64 = steamID64
        self.personaName = personaName
        self.profileURL = profileURL
        self.avatarURL = avatarURL
    }
}

public struct SteamOwnedGame: Identifiable, Equatable, Sendable {
    public var id: Int { appID }
    public let appID: Int
    public let name: String
    /// Total playtime in minutes (`playtime_forever`).
    public let playtimeMinutes: Int
    public let iconURL: URL?
    public let lastPlayed: Date?

    public init(appID: Int, name: String, playtimeMinutes: Int = 0, iconURL: URL? = nil, lastPlayed: Date? = nil) {
        self.appID = appID
        self.name = name
        self.playtimeMinutes = playtimeMinutes
        self.iconURL = iconURL
        self.lastPlayed = lastPlayed
    }

    public static func iconURL(appID: Int, hash: String) -> URL? {
        let trimmed = hash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: "https://media.steampowered.com/steamcommunity/public/images/apps/\(appID)/\(trimmed).jpg")
    }
}

public struct SteamAccountSnapshot: Equatable, Sendable {
    public let player: SteamPlayer
    public let games: [SteamOwnedGame]

    public init(player: SteamPlayer, games: [SteamOwnedGame]) {
        self.player = player
        self.games = games
    }
}

public enum SteamWebAPIError: Error, LocalizedError, Equatable, Sendable {
    case invalidCredentials
    case unauthorized
    case rateLimited
    case privateLibrary
    case network(String)
    case decoding(String)
    case unexpectedHTTP(Int)

    public var errorDescription: String? {
        switch self {
        case .invalidCredentials:
            "凭据格式不对：SteamID64 应为 17 位数字，Web API Key 为 32 位十六进制字符"
        case .unauthorized:
            "Steam 账号不存在，或 Web API Key 无效/已失效"
        case .rateLimited:
            "Steam Web API 请求过于频繁，请稍后重试"
        case .privateLibrary:
            "无法读取游戏库存：请在 Steam 隐私设置中将「游戏详情」设为公开"
        case .network(let message):
            "网络请求失败：\(message)"
        case .decoding(let message):
            "Steam 返回数据无法解析：\(message)"
        case .unexpectedHTTP(let code):
            "Steam 返回异常状态码：\(code)"
        }
    }
}

/// Minimal transport seam so the client can be unit-tested without networking.
public protocol HTTPDataFetching: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPClient: HTTPDataFetching, @unchecked Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SteamWebAPIError.network("非 HTTP 响应")
        }
        return (data, http)
    }
}

/// Reads a Steam account profile and owned-games library through the public
/// Steam Web API (`ISteamUser/GetPlayerSummaries` + `IPlayerService/GetOwnedGames`).
public struct SteamWebAPIClient: Sendable {
    private let http: any HTTPDataFetching
    private let baseURL: URL

    public init(
        http: any HTTPDataFetching = URLSessionHTTPClient(),
        baseURL: URL = URL(string: "https://api.steampowered.com")!
    ) {
        self.http = http
        self.baseURL = baseURL
    }

    // MARK: - Public API

    public func fetchPlayer(credentials: SteamCredentials) async throws -> SteamPlayer {
        let creds = try validated(credentials)
        var request = try makeRequest(
            path: "ISteamUser/GetPlayerSummaries/v0002/",
            query: [
                URLQueryItem(name: "key", value: creds.webAPIKey),
                URLQueryItem(name: "steamids", value: creds.steamID64),
                URLQueryItem(name: "format", value: "json"),
            ]
        )
        request.httpMethod = "GET"
        let data = try await send(request, key: creds.webAPIKey)
        let envelope: PlayerSummariesEnvelope
        do {
            envelope = try JSONDecoder().decode(PlayerSummariesEnvelope.self, from: data)
        } catch {
            throw SteamWebAPIError.decoding(error.localizedDescription)
        }
        guard let player = envelope.response?.players?.first else {
            throw SteamWebAPIError.unauthorized
        }
        let profileURL = player.profileurl.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        let avatarURL = player.avatarfull.flatMap { $0.isEmpty ? nil : URL(string: $0) }
        return SteamPlayer(
            steamID64: player.steamid,
            personaName: player.personaname,
            profileURL: profileURL,
            avatarURL: avatarURL
        )
    }

    public func fetchOwnedGames(credentials: SteamCredentials) async throws -> [SteamOwnedGame] {
        let creds = try validated(credentials)
        var request = try makeRequest(
            path: "IPlayerService/GetOwnedGames/v0001/",
            query: [
                URLQueryItem(name: "key", value: creds.webAPIKey),
                URLQueryItem(name: "steamid", value: creds.steamID64),
                URLQueryItem(name: "include_appinfo", value: "1"),
                URLQueryItem(name: "include_played_free_games", value: "1"),
                URLQueryItem(name: "format", value: "json"),
            ]
        )
        request.httpMethod = "GET"
        let data = try await send(request, key: creds.webAPIKey)
        let envelope: OwnedGamesEnvelope
        do {
            envelope = try JSONDecoder().decode(OwnedGamesEnvelope.self, from: data)
        } catch {
            throw SteamWebAPIError.decoding(error.localizedDescription)
        }
        guard let body = envelope.response else {
            throw SteamWebAPIError.privateLibrary
        }
        // `response: {}` (no `games` key at all) means the account's privacy
        // settings hide game details, even when `game_count` is present.
        guard let dtos = body.games else {
            throw SteamWebAPIError.privateLibrary
        }

        let games = dtos.map { dto -> SteamOwnedGame in
            let cleanedName = dto.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let lastPlayed = (dto.rtimeLastPlayed ?? 0) > 0
                ? Date(timeIntervalSince1970: TimeInterval(dto.rtimeLastPlayed ?? 0))
                : nil
            return SteamOwnedGame(
                appID: dto.appid,
                name: cleanedName.isEmpty ? "App \(dto.appid)" : cleanedName,
                playtimeMinutes: dto.playtimeForever ?? 0,
                iconURL: SteamOwnedGame.iconURL(appID: dto.appid, hash: dto.imgIconUrl ?? ""),
                lastPlayed: lastPlayed
            )
        }
        // Deterministic order: most played first, then by title.
        return games.sorted { lhs, rhs in
            if lhs.playtimeMinutes != rhs.playtimeMinutes { return lhs.playtimeMinutes > rhs.playtimeMinutes }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    public func verify(credentials: SteamCredentials) async throws -> SteamAccountSnapshot {
        let player = try await fetchPlayer(credentials: credentials)
        let games = try await fetchOwnedGames(credentials: credentials)
        return SteamAccountSnapshot(player: player, games: games)
    }

    // MARK: - Request helpers

    private func validated(_ credentials: SteamCredentials) throws -> SteamCredentials {
        let creds = credentials.trimmed
        guard creds.isValid else { throw SteamWebAPIError.invalidCredentials }
        return creds
    }

    private func makeRequest(path: String, query: [URLQueryItem]) throws -> URLRequest {
        guard var components = URLComponents(
            url: baseURL.appendingPathComponent(path),
            resolvingAgainstBaseURL: false
        ) else {
            throw SteamWebAPIError.network("无法构造请求地址")
        }
        components.queryItems = query
        guard let url = components.url else {
            throw SteamWebAPIError.network("无法构造请求地址")
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private func send(_ request: URLRequest, key: String) async throws -> Data {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await http.data(for: request)
        } catch let error as SteamWebAPIError {
            throw error
        } catch {
            let message = error.localizedDescription.replacingOccurrences(of: key, with: "***")
            throw SteamWebAPIError.network(message)
        }
        switch response.statusCode {
        case 200..<300:
            return data
        case 401, 403:
            throw SteamWebAPIError.unauthorized
        case 429:
            throw SteamWebAPIError.rateLimited
        default:
            throw SteamWebAPIError.unexpectedHTTP(response.statusCode)
        }
    }
}

// MARK: - Wire format

private struct PlayerSummariesEnvelope: Decodable {
    let response: PlayerSummariesBody?
}

private struct PlayerSummariesBody: Decodable {
    let players: [PlayerSummaryDTO]?
}

private struct PlayerSummaryDTO: Decodable {
    let steamid: String
    let personaname: String
    let profileurl: String?
    let avatarfull: String?
}

private struct OwnedGamesEnvelope: Decodable {
    let response: OwnedGamesBody?
}

private struct OwnedGamesBody: Decodable {
    let games: [OwnedGamesDTO]?
}

private struct OwnedGamesDTO: Decodable {
    let appid: Int
    let name: String?
    let playtimeForever: Int?
    let imgIconUrl: String?
    let rtimeLastPlayed: Int?

    enum CodingKeys: String, CodingKey {
        case appid, name
        case playtimeForever = "playtime_forever"
        case imgIconUrl = "img_icon_url"
        case rtimeLastPlayed = "rtime_last_played"
    }
}

public extension GameItem {
    /// Maps a Steam Web API owned game into the shell's `GameItem`.
    /// Artwork is resolved from Steam's public CDN; install state starts false
    /// because the library API does not expose local depot presence.
    init(steamGame: SteamOwnedGame, compatibility: CompatibilityTier = .unverified) {
        self.init(
            appID: steamGame.appID,
            title: steamGame.name,
            coverURL: GameItem.steamCoverURL(appID: steamGame.appID),
            heroURL: GameItem.steamHeroURL(appID: steamGame.appID),
            isInstalled: false,
            isDownloading: false,
            downloadProgress: 0,
            playtimeMinutes: steamGame.playtimeMinutes,
            compatibility: compatibility,
            cloudState: .unknown,
            lastPlayed: steamGame.lastPlayed,
            isFavorite: false
        )
    }
}
