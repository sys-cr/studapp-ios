//
//  EventPlaceTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Places of course dates as the location route delivers them: names,
//  coordinates and a link to the site's room finder, checked at the edge.
//

@testable import StudIpCore
import XCTest

final class EventPlaceTests: StudIpTestCase {
    private func decode(_ json: String) throws -> [String: [EventPlace]] {
        try JsonApiClient.decodeEventPlaces(from: Data(json.utf8))
    }

    func test_aPlaceWithCoordinatesAndLinkIsKept() throws {
        let places = try self.decode("""
        { "data": [ { "dateId": "d1", "places": [
          { "name": "Geb. 1101 · A310", "coordinates": { "lat": 52.3822, "lon": 9.7178 },
            "link": "https://example.org/finder?r=a310" } ] } ] }
        """)
        let place = try XCTUnwrap(places["d1"]?.first)
        XCTAssertEqual(place.name, "Geb. 1101 · A310")
        XCTAssertEqual(place.latitude, 52.3822)
        XCTAssertEqual(place.longitude, 9.7178)
        XCTAssertEqual(place.link?.absoluteString, "https://example.org/finder?r=a310")
    }

    func test_onlyHttpsLinksAreKept() throws {
        let places = try self.decode("""
        { "data": [ { "dateId": "d1", "places": [
          { "name": "A", "link": "http://example.org/a" },
          { "name": "B", "link": "javascript:alert(1)" } ] } ] }
        """)
        XCTAssertEqual(places["d1"]?.map(\.name), ["A", "B"])
        XCTAssertEqual(places["d1"]?.compactMap(\.link), [])
    }

    func test_coordinatesOutOfRangeAreDropped() throws {
        let places = try self.decode("""
        { "data": [ { "dateId": "d1", "places": [
          { "name": "A", "coordinates": { "lat": 123.0, "lon": 9.7 } } ] } ] }
        """)
        XCTAssertNil(places["d1"]?.first?.latitude)
        XCTAssertNil(places["d1"]?.first?.mapsURL)
    }

    func test_placesWithoutNameAreSkipped() throws {
        let places = try self.decode("""
        { "data": [ { "dateId": "d1", "places": [ { "name": "  " }, { "name": "B" } ] } ] }
        """)
        XCTAssertEqual(places["d1"]?.map(\.name), ["B"])
    }

    func test_theMapsLinkCarriesOnlyCoordinatesAndName() throws {
        let place = EventPlace(name: "Geb. 1101 · A310", latitude: 52.3822, longitude: 9.7178, link: nil)
        let url = try XCTUnwrap(place.mapsURL)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(url.host, "maps.apple.com")
        XCTAssertEqual(Set(items.map(\.name)), ["ll", "q"])
        XCTAssertEqual(items.first { $0.name == "ll" }?.value, "52.3822,9.7178")
    }

    func test_aPlaceWithoutCoordinatesHasNoMapsLink() {
        XCTAssertNil(EventPlace(name: "A", latitude: nil, longitude: nil, link: nil).mapsURL)
    }

    func test_theFreeTextRoomBecomesASearchQuery() throws {
        let url = try XCTUnwrap(EventPlace.mapsSearchURL(forFreeText: "  Musterstraße 1, 12345 Musterstadt "))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(url.host, "maps.apple.com")
        XCTAssertEqual(items.map(\.name), ["q"])
        XCTAssertEqual(items.first?.value, "Musterstraße 1, 12345 Musterstadt")
    }

    func test_aFreeTextWithoutContentGetsNoSearch() {
        for text in ["", "   ", "\n"] {
            XCTAssertNil(EventPlace.mapsSearchURL(forFreeText: text), text.debugDescription)
        }
    }

    func test_idsAreSentInBatchesOfFifty() {
        let ids = (0 ..< 120).map { "d\($0)" }
        XCTAssertEqual(JsonApiClient.eventPlaceBatches(ids).map(\.count), [50, 50, 20])
    }

    func test_theFeatureFollowsTheDiscovery() {
        XCTAssertEqual(EventPlaceCapability.featureKey, "eventPlaces")
        XCTAssertEqual(EventPlaceCapability.route, "app-connect/course-dates/places")
    }
}
