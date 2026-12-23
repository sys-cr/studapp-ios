//
//  PersistenceMigrationTests.swift
//  StudIpPlatform / Tests / Persistence
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  An on-disk store written with the previous model version must open with
//  the current model through automatic lightweight migration: the dropped
//  holiday and security-event entities disappear, every other row survives.
//
//  iOS-only: the SPM CLI on macOS does not compile `.xcdatamodeld`.
//

#if os(iOS)

    import CoreData
    @testable import StudIpPlatform
    import XCTest

    final class PersistenceMigrationTests: XCTestCase {
        private var storeDirectory: URL!

        override func setUpWithError() throws {
            try super.setUpWithError()
            self.storeDirectory = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: self.storeDirectory, withIntermediateDirectories: true)
        }

        override func tearDownWithError() throws {
            try? FileManager.default.removeItem(at: self.storeDirectory)
            try super.tearDownWithError()
        }

        func test_currentModel_hasNoDroppedEntities() {
            let model = PersistenceController(inMemory: true).container.managedObjectModel
            XCTAssertNil(model.entitiesByName["CDHoliday"])
            XCTAssertNil(model.entitiesByName["CDSecurityEvent"])
            XCTAssertNotNil(model.entitiesByName["CDSemester"])
        }

        func test_previousVersionStore_migratesLightweight_keepsRows() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp.sqlite")
            try Self.writeLegacyStore(at: storeURL)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]

            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration failed: \(String(describing: loadError))")

            let request = NSFetchRequest<NSManagedObject>(entityName: "CDSemester")
            let semesters = try container.viewContext.fetch(request)
            XCTAssertEqual(semesters.compactMap { $0.value(forKey: "id") as? String }, ["sem-1"])

            let migratedModel = try XCTUnwrap(container.persistentStoreCoordinator.managedObjectModel)
            XCTAssertNil(migratedModel.entitiesByName["CDHoliday"])
            XCTAssertNil(migratedModel.entitiesByName["CDSecurityEvent"])
        }

        // MARK: - Helpers

        /// Writes a store with the previous model version, holding one
        /// semester, one holiday and one security-event row.
        func test_version7Store_migratesLightweight_addsAvatarColumn() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp7.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 7.mom")))
            XCTAssertNil(legacy.entitiesByName["CDBlubberComment"]?.attributesByName["authorAvatarURL"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let comment = NSEntityDescription.insertNewObject(forEntityName: "CDBlubberComment", into: context)
            let now = Date()
            comment.setValuesForKeys(["id": "c-1", "orgId": "dev", "threadId": "t-1", "mkdate": now, "chdate": now])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 7 → 8 failed: \(String(describing: loadError))")
            let rows = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDBlubberComment"))
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "id") as? String }, ["c-1"])
            XCTAssertNil(rows.first?.value(forKey: "authorAvatarURL"))
        }

        /// Version 10 adds the course-assignment column to announcements.
        func test_version9Store_migratesLightweight_addsAnnouncementCourseIds() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp9.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 9.mom")))
            XCTAssertNil(legacy.entitiesByName["CDAnnouncement"]?.attributesByName["courseIds"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let news = NSEntityDescription.insertNewObject(forEntityName: "CDAnnouncement", into: context)
            let now = Date()
            news.setValuesForKeys([
                "id": "n-1", "orgId": "dev", "seminarId": "c-1", "topic": "Alt", "bodyHtml": "", "bodyPlain": "",
                "mkdate": now, "chdate": now
            ])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 9 → 10 failed: \(String(describing: loadError))")
            let rows = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDAnnouncement"))
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "seminarId") as? String }, ["c-1"])
            XCTAssertNil(rows.first?.value(forKey: "courseIds"))
        }

        /// Version 12 adds the two forum entities and leaves the rest alone.
        func test_version11Store_migratesLightweight_addsForumEntities() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp11.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 11.mom")))
            XCTAssertNil(legacy.entitiesByName["CDForumPosting"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let comment = NSEntityDescription.insertNewObject(forEntityName: "CDBlubberComment", into: context)
            let now = Date()
            comment.setValuesForKeys(["id": "c-1", "orgId": "dev", "threadId": "t-1", "mkdate": now, "chdate": now])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 11 → 12 failed: \(String(describing: loadError))")

            let rows = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDBlubberComment"))
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "id") as? String }, ["c-1"])
            for entity in ["CDForumDiscussion", "CDForumPosting"] {
                let row = NSEntityDescription.insertNewObject(forEntityName: entity, into: container.viewContext)
                row.setValuesForKeys(["id": "f-1", "orgId": "dev", "mkdate": now, "chdate": now])
                row.setValue("x", forKey: entity == "CDForumPosting" ? "discussionId" : "courseId")
            }
            XCTAssertNoThrow(try container.viewContext.save())
        }

        /// Version 13 adds the picture to courses and the sender name to
        /// messages, and keeps the cached rows of both.
        func test_version12Store_migratesLightweight_addsCoursePictureAndSenderName() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp12.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 12.mom")))
            XCTAssertNil(legacy.entitiesByName["CDCourse"]?.attributesByName["avatarURL"])
            XCTAssertNil(legacy.entitiesByName["CDMessage"]?.attributesByName["senderName"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let course = NSEntityDescription.insertNewObject(forEntityName: "CDCourse", into: context)
            let now = Date()
            course.setValuesForKeys([
                "id": "c-1", "orgId": "dev", "title": "Analysis", "colorGroup": 2, "mkdate": now, "chdate": now
            ])
            let message = NSEntityDescription.insertNewObject(forEntityName: "CDMessage", into: context)
            message.setValuesForKeys([
                "id": "m-1", "orgId": "dev", "subject": "Alt", "isRead": false, "mkdate": now, "chdate": now
            ])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 12 → 13 failed: \(String(describing: loadError))")

            let rows = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDCourse"))
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "title") as? String }, ["Analysis"])
            XCTAssertEqual(rows.first?.value(forKey: "colorGroup") as? Int, 2)
            let row = try XCTUnwrap(rows.first)
            XCTAssertNil(row.value(forKey: "avatarURL"))
            row.setValue("https://studip.example/pictures/course/c-1_medium.webp", forKey: "avatarURL")

            let messages = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDMessage"))
            XCTAssertEqual(messages.compactMap { $0.value(forKey: "subject") as? String }, ["Alt"])
            let migrated = try XCTUnwrap(messages.first)
            XCTAssertNil(migrated.value(forKey: "senderName"))
            migrated.setValue("Ada Lovelace", forKey: "senderName")
            XCTAssertNoThrow(try container.viewContext.save())
        }

        /// Version 14 notes in which discussions the person wrote and which
        /// they subscribed to.
        func test_version13Store_migratesLightweight_addsForumMarks() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp13.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 13.mom")))
            XCTAssertNil(legacy.entitiesByName["CDForumDiscussion"]?.attributesByName["isMine"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let now = Date()
            NSEntityDescription.insertNewObject(forEntityName: "CDForumDiscussion", into: context).setValuesForKeys([
                "id": "d-1", "orgId": "dev", "courseId": "c-1", "title": "Frage", "mkdate": now, "chdate": now
            ])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 13 → 14 failed: \(String(describing: loadError))")

            let rows = try container.viewContext.fetch(
                NSFetchRequest<NSManagedObject>(entityName: "CDForumDiscussion")
            )
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "title") as? String }, ["Frage"])
            XCTAssertEqual(rows.first?.value(forKey: "isMine") as? Bool, false)
            XCTAssertEqual(rows.first?.value(forKey: "isSubscribed") as? Bool, false)
        }

        /// Version 11 adds the cancelled flag to events.
        func test_version10Store_migratesLightweight_addsCancelledFlag() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp10.sqlite")
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 10.mom")))
            XCTAssertNil(legacy.entitiesByName["CDEvent"]?.attributesByName["isCancelled"])
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: storeURL)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let event = NSEntityDescription.insertNewObject(forEntityName: "CDEvent", into: context)
            let now = Date()
            event.setValuesForKeys([
                "id": "e-1", "orgId": "dev", "title": "Vorlesung", "descriptionHtml": "", "descriptionPlain": "",
                "start": now, "end": now, "mkdate": now, "chdate": now
            ])
            try context.save()
            try coordinator.remove(store)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]
            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 10 → 11 failed: \(String(describing: loadError))")
            let rows = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDEvent"))
            XCTAssertEqual(rows.compactMap { $0.value(forKey: "id") as? String }, ["e-1"])
            XCTAssertEqual(rows.first?.value(forKey: "isCancelled") as? Bool, false)
        }

        func test_version6Store_migratesLightweight_addsBlubberEntities() throws {
            let storeURL = self.storeDirectory.appendingPathComponent("StudApp6.sqlite")
            try Self.writeVersion6Store(at: storeURL)

            let current = PersistenceController(inMemory: true).container.managedObjectModel
            let container = NSPersistentContainer(name: "StudApp", managedObjectModel: current)
            let description = NSPersistentStoreDescription(url: storeURL)
            description.shouldInferMappingModelAutomatically = true
            description.shouldMigrateStoreAutomatically = true
            container.persistentStoreDescriptions = [description]

            var loadError: Error?
            container.loadPersistentStores { _, error in loadError = error }
            XCTAssertNil(loadError, "Lightweight migration 6 → 7 failed: \(String(describing: loadError))")

            let messages = try container.viewContext.fetch(NSFetchRequest<NSManagedObject>(entityName: "CDMessage"))
            XCTAssertEqual(messages.compactMap { $0.value(forKey: "id") as? String }, ["m-1"])
            for entity in ["CDBlubberThread", "CDBlubberComment", "CDBlubberOutboxItem"] {
                XCTAssertNotNil(current.entitiesByName[entity], "\(entity) missing from the current model")
                XCTAssertEqual(
                    try container.viewContext.count(for: NSFetchRequest<NSManagedObject>(entityName: entity)),
                    0
                )
            }
        }

        private static func writeVersion6Store(at url: URL) throws {
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 6.mom")))
            XCTAssertNil(legacy.entitiesByName["CDBlubberThread"], "Fixture model must predate the Blubber entities")
            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator
            let message = NSEntityDescription.insertNewObject(forEntityName: "CDMessage", into: context)
            let now = Date()
            message.setValuesForKeys([
                "id": "m-1",
                "orgId": "dev",
                "subject": "Alt",
                "isRead": false,
                "mkdate": now,
                "chdate": now
            ])
            try context.save()
            try coordinator.remove(store)
        }

        private static func writeLegacyStore(at url: URL) throws {
            let momd = try XCTUnwrap(PersistenceController.modelURL)
            let legacy = try XCTUnwrap(
                NSManagedObjectModel(contentsOf: momd.appendingPathComponent("StudApp 5.mom"))
            )
            XCTAssertNotNil(legacy.entitiesByName["CDHoliday"], "Fixture model must still carry the dropped entity")
            XCTAssertNotNil(
                legacy.entitiesByName["CDSecurityEvent"],
                "Fixture model must still carry the dropped entity"
            )

            let coordinator = NSPersistentStoreCoordinator(managedObjectModel: legacy)
            let store = try coordinator.addPersistentStore(type: .sqlite, at: url)
            let context = NSManagedObjectContext(.mainQueue)
            context.persistentStoreCoordinator = coordinator

            let semester = NSEntityDescription.insertNewObject(forEntityName: "CDSemester", into: context)
            let now = Date()
            semester.setValuesForKeys([
                "id": "sem-1", "orgId": "dev", "title": "WiSe", "start": now, "end": now,
                "startOfLectures": now, "endOfLectures": now
            ])
            let holiday = NSEntityDescription.insertNewObject(forEntityName: "CDHoliday", into: context)
            holiday.setValuesForKeys(["orgId": "dev", "dateString": "2026-05-01", "name": "Tag der Arbeit"])
            let event = NSEntityDescription.insertNewObject(forEntityName: "CDSecurityEvent", into: context)
            event.setValuesForKeys(["id": UUID(), "orgId": "dev", "kind": "userLogout", "timestamp": now])
            try context.save()
            try coordinator.remove(store)
        }
    }

#endif
