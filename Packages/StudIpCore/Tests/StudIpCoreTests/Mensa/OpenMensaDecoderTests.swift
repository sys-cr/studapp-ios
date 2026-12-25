//
//  OpenMensaDecoderTests.swift
//  StudIpCoreTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decode tests for the OpenMensa v2 wire format, against payload shapes
//  captured from the live Hannover feed (verified 2026-06-10): partial/`null`
//  price keys, free-form categories, mixed notes.
//

@testable import StudIpCore
import XCTest

final class OpenMensaDecoderTests: StudIpTestCase {
    private func data(_ s: String) -> Data {
        Data(s.utf8)
    }

    // MARK: - Meals

    func test_openmensa_decode_meal_notes_category() throws {
        let meals = try OpenMensaDecoder.decodeMeals(from: self.data("""
        [{"id":42,"name":"Gemüse-Curry","category":"VEGAN",
          "notes":["vegan","mit Knoblauch"],
          "prices":{"students":2.1,"employees":3.5}}]
        """))
        XCTAssertEqual(meals.count, 1)
        XCTAssertEqual(meals[0].id, 42)
        XCTAssertEqual(meals[0].name, "Gemüse-Curry")
        XCTAssertEqual(meals[0].category, "VEGAN")
        XCTAssertEqual(meals[0].notes, ["vegan", "mit Knoblauch"])
        XCTAssertEqual(meals[0].studentPrice, 2.1)
        XCTAssertEqual(meals[0].prices["employees"], 3.5)
    }

    func test_openmensa_prices_optionalMap_handlesMissingAndNullKeys() throws {
        // Real observation: `"pupils": null` at Hannover Hauptmensa; `others`
        // absent entirely; integer price for `students`.
        let meals = try OpenMensaDecoder.decodeMeals(from: self.data("""
        [{"id":1,"name":"Eintopf","category":"FRIENDS","notes":[],
          "prices":{"students":2,"employees":3.8,"pupils":null}}]
        """))
        let prices = meals[0].prices
        XCTAssertEqual(prices["students"], 2.0)
        XCTAssertEqual(prices["employees"], 3.8)
        XCTAssertNil(prices["pupils"]) // null treated as "no price"
        XCTAssertNil(prices["others"]) // absent key
        XCTAssertEqual(prices.count, 2)
    }

    func test_suppliedPrices_listEveryTierInOrder_andSkipNulls() throws {
        let meals = try OpenMensaDecoder.decodeMeals(from: self.data("""
        [{"id":1,"name":"Eintopf","prices":{"others":4.6,"pupils":null,"employees":3.8,"students":2}},
         {"id":2,"name":"Suppe","prices":{"pupils":1.9,"others":3.1}}]
        """))
        let all = meals[0].suppliedPrices()
        XCTAssertEqual(all.map(\.tier), ["students", "employees", "others"])
        XCTAssertEqual(all.map(\.price), [2.0, 3.8, 4.6])
        XCTAssertEqual(meals[0].suppliedPrices(in: Meal.compactPriceTiers).map(\.tier), ["students", "employees"])
        XCTAssertEqual(meals[1].suppliedPrices().map(\.tier), ["pupils", "others"])
        XCTAssertTrue(meals[1].suppliedPrices(in: Meal.compactPriceTiers).isEmpty)
        XCTAssertEqual(Meal.priceTiers, ["students", "employees", "pupils", "others"])
    }

    func test_openmensa_meal_missingOptionalFields_default() throws {
        // category + notes absent → empty, not an error.
        let meals = try OpenMensaDecoder.decodeMeals(from: self.data("""
        [{"id":7,"name":"Tagessuppe","prices":{}}]
        """))
        XCTAssertEqual(meals[0].category, "")
        XCTAssertTrue(meals[0].notes.isEmpty)
        XCTAssertTrue(meals[0].prices.isEmpty)
    }

    func test_openmensa_emptyMeals_returnsEmptyArray() throws {
        XCTAssertTrue(try OpenMensaDecoder.decodeMeals(from: self.data("[]")).isEmpty)
    }

    func test_openmensa_duplicateMealIds_collapseToFirstOccurrence() throws {
        // Some canteens list the same dish once per serving counter, so the
        // feed repeats a meal id. The decoder keeps the first occurrence and
        // drops the rest, preserving order → the day card shows each dish once.
        let meals = try OpenMensaDecoder.decodeMeals(from: self.data("""
        [{"id":5,"name":"Pizza","category":"A","notes":[],"prices":{"students":2.5}},
         {"id":9,"name":"Salat","category":"B","notes":[],"prices":{"students":1.5}},
         {"id":5,"name":"Pizza","category":"A","notes":[],"prices":{"students":2.5}}]
        """))
        XCTAssertEqual(meals.map(\.id), [5, 9])
        XCTAssertEqual(meals.map(\.name), ["Pizza", "Salat"])
    }

    func test_openmensa_malformedMeals_throws() {
        XCTAssertThrowsError(try OpenMensaDecoder.decodeMeals(from: self.data("{\"not\":\"an array\"}"))) {
            XCTAssertEqual($0 as? MensaError, .malformedResponse)
        }
    }

    // MARK: - Days list

    func test_openmensa_days_listsPlannedDaysWithClosedFlag() throws {
        // Captured shape of `/canteens/6/days?start=2026-09-28&limit=14`
        // (weekend absent = no plan), with one closed day.
        let days = try OpenMensaDecoder.decodeDays(from: self.data("""
        [{"date":"2026-09-28","closed":false},{"date":"2026-09-29","closed":true},
         {"date":"2026-10-02","closed":false}]
        """))
        XCTAssertEqual(days, [
            OpenMensaDay(date: "2026-09-28", closed: false),
            OpenMensaDay(date: "2026-09-29", closed: true),
            OpenMensaDay(date: "2026-10-02", closed: false)
        ])
        XCTAssertFalse(days.contains { $0.date == "2026-09-30" }, "a missing date is not invented")
    }

    func test_openmensa_days_emptyList_isEmpty() throws {
        XCTAssertEqual(try OpenMensaDecoder.decodeDays(from: self.data("[]")), [])
    }

    func test_openmensa_days_dropsBadDatesAndDuplicates() throws {
        let days = try OpenMensaDecoder.decodeDays(from: self.data("""
        [{"date":"2026-9-1","closed":false},{"date":"../x","closed":false},
         {"date":"2026-10-01","closed":true},{"date":"2026-10-01","closed":false}]
        """))
        XCTAssertEqual(days, [OpenMensaDay(date: "2026-10-01", closed: true)])
    }

    func test_openmensa_days_malformed_throws() {
        for body in ["{\"date\":\"2026-06-10\",\"closed\":true}", "[{\"date\":\"2026-06-10\"}]", "<html>"] {
            XCTAssertThrowsError(try OpenMensaDecoder.decodeDays(from: self.data(body)), body) {
                XCTAssertEqual($0 as? MensaError, .malformedResponse)
            }
        }
    }

    func test_openmensa_isDayKey() {
        XCTAssertTrue(OpenMensaDecoder.isDayKey("2026-10-01"))
        for bad in ["2026-10-1", "20261-0-01", "2026-1a-01", "2026-10-01-", "", "abcd-ef-gh"] {
            XCTAssertFalse(OpenMensaDecoder.isDayKey(bad), bad)
        }
    }

    // MARK: - Canteen metadata

    func test_openmensa_decode_canteen_nameCity() throws {
        let canteen = try OpenMensaDecoder.decodeCanteen(from: self.data("""
        {"id":6,"name":"Hannover Hauptmensa","city":"Hannover","address":"Callinstr."}
        """))
        XCTAssertEqual(canteen.id, 6)
        XCTAssertEqual(canteen.name, "Hannover Hauptmensa")
        XCTAssertEqual(canteen.city, "Hannover")
    }

    func test_openmensa_decode_canteen_emptyCity_isNil() throws {
        let canteen = try OpenMensaDecoder.decodeCanteen(from: self.data("""
        {"id":7,"name":"Contine","city":""}
        """))
        XCTAssertNil(canteen.city)
    }

    func test_openmensa_decode_canteen_malformed_throws() {
        XCTAssertThrowsError(try OpenMensaDecoder.decodeCanteen(from: self.data("[]"))) {
            XCTAssertEqual($0 as? MensaError, .malformedResponse)
        }
    }

    // MARK: - Date path

    /// A device set to the Buddhist calendar still asks for the Gregorian year.
    func test_openmensa_dayPathComponent_ignoresTheDeviceCalendar() throws {
        var buddhist = Calendar(identifier: .buddhist)
        buddhist.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        // 2026-06-06T22:30:00Z, already the 7th in Berlin.
        let date = Date(timeIntervalSince1970: 1_780_785_000)
        XCTAssertEqual(OpenMensaDecoder.dayPathComponent(for: date, calendar: buddhist), "2026-06-07")
    }

    func test_openmensa_dayPathComponent_formatsISODate() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .current
        let comps = DateComponents(year: 2_026, month: 6, day: 7)
        let date = cal.date(from: comps) ?? Date()
        XCTAssertEqual(OpenMensaDecoder.dayPathComponent(for: date, calendar: cal), "2026-06-07")
    }
}
