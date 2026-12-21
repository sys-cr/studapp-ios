//
//  CoursewareWebLink.swift
//  StudIpCore / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The web address of a Courseware page, for everything the app does not
//  show itself. It is built from the institution's own web root, never
//  from a payload URL, and carries no token: the person opens it in the
//  default browser, which has its own Stud.IP session (as the course
//  sign-up does on iOS, without a web-login ticket).
//

import Foundation

public enum CoursewareWebLink {
    /// `<webRoot>/dispatch.php/course/courseware/courseware/{unitId}?cid={courseId}#/structural_element/{elementId}`,
    /// or `nil` when an id breaks the id rules or the web root is not http(s).
    public static func page(webRoot: URL?, courseId: String, unitId: String, elementId: String?) -> URL? {
        guard let webRoot,
              ["https", "http"].contains(webRoot.scheme?.lowercased() ?? ""),
              webRoot.host?.isEmpty == false,
              CoursewareIds.isValidCourseId(courseId),
              CoursewareIds.isValidNumeric(unitId)
        else { return nil }
        if let elementId, CoursewareIds.isValidNumeric(elementId) == false { return nil }
        let base = webRoot
            .appendingPathComponent("dispatch.php")
            .appendingPathComponent("course")
            .appendingPathComponent("courseware")
            .appendingPathComponent("courseware")
            .appendingPathComponent(unitId)
        guard var components = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
        components.queryItems = [URLQueryItem(name: "cid", value: courseId)]
        if let elementId {
            components.fragment = "/structural_element/\(elementId)"
        }
        return components.url
    }
}
