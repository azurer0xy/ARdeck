// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 ARdeck contributors
import XCTest
@testable import ARdeckCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Scripted transport: records requests and returns queued responses.
private final class StubHTTP: HTTPDataFetching, @unchecked Sendable {
    struct Reply {
        let status: Int
        let body: Data
    }

    private let lock = NSLock()
    private var replies: [Reply]
    private(set) var requests: [URLRequest] = []

    init(replies: [Reply]) {
        self.replies = replies
    }

    convenience init(status: Int, json: String) {
        self.init(replies: [Reply(status: status, body: Data(json.utf8))])
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let reply: Reply = lock.withLock {
            requests.append(request)
            return replies.isEmpty ? Reply(status: 500, body: Data()) : replies.removeFirst()
        }
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: reply.status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (reply.body, response)
    }
}

final class SteamWebAPITests: XCTestCase {
    private let validKey = String(repeating: "a1", count: 16)
    private let validID = "76561199511665349"

    private var credentials: SteamCredentials {
        SteamCredentials(steamID64: validID, webAPIKey: validKey)
    }

    private let playerJSON = """
    {"response":{"players":[{"steamid":"76561199511665349","communityvisibilitystate":3,"profilestate":1,"personaname":"Azurer0xy","profileurl":"https://steamcommunity.com/profiles/76561199511665349/","avatar":"https://avatars.steamstatic.com/e2a9f74dd30f7f3369f929adc31745938b0a5b2a.jpg","avatarmedium":"https://avatars.steamstatic.com/e2a9f74dd30f7f3369f929adc31745938b0a5b2a_medium.jpg","avatarfull":"https://avatars.steamstatic.com/e2a9f74dd30f7f3369f929adc31745938b0a5b2a_full.jpg","lastlogoff":1798000000,"personastate":1}]}}
    """

    private let ownedJSON = """
    {"response":{"game_count":4,"games":[
      {"appid":550,"name":"Left 4 Dead 2","playtime_forever":440,"img_icon_url":"7d5a243f9500d2f8467312822f8af2a2928777ed","rtime_last_played":1797000000,"has_community_visible_stats":true},
      {"appid":730,"name":"Counter-Strike 2","playtime_forever":97280,"img_icon_url":"8dbc71957312bbd3baea65848b545be9eae2a355","rtime_last_played":0},
      {"appid":500,"name":"Left 4 Dead","playtime_forever":0},
      {"appid":999001,"playtime_forever":12,"img_icon_url":""}
    ]}}
    """

    // MARK: - Credential validation

    func testRejectsMalformedCredentialsWithoutNetwork() async {
        let stub = StubHTTP(status: 200, json: "{}")
        let client = SteamWebAPIClient(http: stub)

        let badID = SteamCredentials(steamID64: "12345", webAPIKey: validKey)
        let badKey = SteamCredentials(steamID64: validID, webAPIKey: "short")

        do {
            _ = try await client.verify(credentials: badID)
            XCTFail("expected invalidCredentials")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .invalidCredentials)
        }
        do {
            _ = try await client.verify(credentials: badKey)
            XCTFail("expected invalidCredentials")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .invalidCredentials)
        }
        XCTAssertTrue(stub.requests.isEmpty)
    }

    func testCredentialsTrimWhitespaceAndValidate() {
        let creds = SteamCredentials(steamID64: " \(validID)\n", webAPIKey: " \(validKey) ").trimmed
        XCTAssertTrue(creds.isValid)
        XCTAssertEqual(creds.steamID64, validID)
        XCTAssertEqual(creds.webAPIKey, validKey)
    }

    // MARK: - Requests & decoding

    func testVerifyBuildsSteamRequestsAndDecodesAccount() async throws {
        let stub = StubHTTP(replies: [
            .init(status: 200, body: Data(playerJSON.utf8)),
            .init(status: 200, body: Data(ownedJSON.utf8)),
        ])
        let client = SteamWebAPIClient(http: stub)

        let snapshot = try await client.verify(credentials: credentials)

        XCTAssertEqual(snapshot.player.personaName, "Azurer0xy")
        XCTAssertEqual(snapshot.player.steamID64, validID)
        XCTAssertEqual(snapshot.player.avatarURL?.absoluteString, "https://avatars.steamstatic.com/e2a9f74dd30f7f3369f929adc31745938b0a5b2a_full.jpg")
        XCTAssertEqual(snapshot.player.profileURL?.absoluteString, "https://steamcommunity.com/profiles/76561199511665349/")

        XCTAssertEqual(snapshot.games.count, 4)
        // Sorted by playtime descending.
        XCTAssertEqual(snapshot.games.map(\.appID), [730, 550, 999001, 500])

        let cs2 = snapshot.games[0]
        XCTAssertEqual(cs2.name, "Counter-Strike 2")
        XCTAssertEqual(cs2.playtimeMinutes, 97280)
        XCTAssertEqual(cs2.iconURL?.absoluteString, "https://media.steampowered.com/steamcommunity/public/images/apps/730/8dbc71957312bbd3baea65848b545be9eae2a355.jpg")
        XCTAssertNil(cs2.lastPlayed, "rtime_last_played = 0 means never played")

        let l4d2 = snapshot.games[1]
        XCTAssertEqual(l4d2.lastPlayed, Date(timeIntervalSince1970: 1_797_000_000))

        let unnamed = snapshot.games[2]
        XCTAssertEqual(unnamed.name, "App 999001", "missing name falls back to App <id>")
        XCTAssertNil(unnamed.iconURL, "empty icon hash yields no URL")

        XCTAssertEqual(stub.requests.count, 2)
        let first = stub.requests[0].url!
        XCTAssertTrue(first.absoluteString.hasPrefix("https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v0002/"))
        XCTAssertEqual(queryValue(first, "steamids"), validID)
        XCTAssertEqual(queryValue(first, "key"), validKey)
        let second = stub.requests[1].url!
        XCTAssertTrue(second.absoluteString.hasPrefix("https://api.steampowered.com/IPlayerService/GetOwnedGames/v0001/"))
        XCTAssertEqual(queryValue(second, "steamid"), validID)
        XCTAssertEqual(queryValue(second, "include_appinfo"), "1")
        XCTAssertEqual(queryValue(second, "include_played_free_games"), "1")
        XCTAssertEqual(queryValue(second, "key"), validKey)
    }

    func testMapsOwnedGameToGameItem() async throws {
        let stub = StubHTTP(replies: [
            .init(status: 200, body: Data(playerJSON.utf8)),
            .init(status: 200, body: Data(ownedJSON.utf8)),
        ])
        let client = SteamWebAPIClient(http: stub)
        let snapshot = try await client.verify(credentials: credentials)

        let item = GameItem(steamGame: snapshot.games[0])
        XCTAssertEqual(item.appID, 730)
        XCTAssertEqual(item.title, "Counter-Strike 2")
        XCTAssertEqual(item.playtimeMinutes, 97280)
        XCTAssertEqual(item.coverURL, GameItem.steamCoverURL(appID: 730))
        XCTAssertEqual(item.heroURL, GameItem.steamHeroURL(appID: 730))
        XCTAssertFalse(item.isInstalled)
        XCTAssertFalse(item.isDownloading)
        XCTAssertEqual(item.compatibility, .unverified)
        XCTAssertEqual(item.cloudState, .unknown)
    }

    // MARK: - Failure modes

    func testInvalidKeySurfacesUnauthorized() async {
        let stub = StubHTTP(status: 403, json: "{}")
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.verify(credentials: credentials)
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .unauthorized)
        }
    }

    func testUnknownSteamIDSurfacesUnauthorized() async {
        let stub = StubHTTP(status: 200, json: "{\"response\":{\"players\":[]}}")
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.fetchPlayer(credentials: credentials)
            XCTFail("expected unauthorized")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .unauthorized)
        }
    }

    func testRateLimitSurfacesRateLimited() async {
        let stub = StubHTTP(status: 429, json: "{}")
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.fetchPlayer(credentials: credentials)
            XCTFail("expected rateLimited")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .rateLimited)
        }
    }

    func testPrivateLibraryIsReported() async {
        let stub = StubHTTP(replies: [
            .init(status: 200, body: Data(playerJSON.utf8)),
            .init(status: 200, body: Data("{\"response\":{}}".utf8)),
        ])
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.verify(credentials: credentials)
            XCTFail("expected privateLibrary")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .privateLibrary)
        }
    }

    func testEmptyLibraryIsNotAnError() async throws {
        let stub = StubHTTP(replies: [
            .init(status: 200, body: Data("{\"response\":{\"game_count\":0,\"games\":[]}}".utf8)),
        ])
        let client = SteamWebAPIClient(http: stub)
        let games = try await client.fetchOwnedGames(credentials: credentials)
        XCTAssertTrue(games.isEmpty)
    }

    func testMalformedJSONSurfacesDecoding() async {
        let stub = StubHTTP(status: 200, json: "not json")
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.fetchPlayer(credentials: credentials)
            XCTFail("expected decoding")
        } catch {
            guard case .decoding = (error as? SteamWebAPIError) else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    func testUnexpectedStatusCode() async {
        let stub = StubHTTP(status: 503, json: "{}")
        let client = SteamWebAPIClient(http: stub)
        do {
            _ = try await client.fetchPlayer(credentials: credentials)
            XCTFail("expected unexpectedHTTP")
        } catch {
            XCTAssertEqual(error as? SteamWebAPIError, .unexpectedHTTP(503))
        }
    }

    // MARK: - Helpers

    private func queryValue(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first { $0.name == name }?
            .value
    }
}
