//
// BlubberSampleScenes.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Debug-only sample scenes shared by the `#Preview`s and the render
// tests, so both show the same views.
//

#if DEBUG
    import SwiftUI

    /// Sample data and composed scenes for the Blubber previews.
    public enum BlubberSampleScenes {
        static let base = Date(timeIntervalSince1970: 1_789_812_000)
        static func at(_ minutesAgo: Double) -> Date {
            self.base.addingTimeInterval(-minutesAgo * 60)
        }

        static func body(_ html: String) -> AttributedString {
            BlubberBodyRenderer.render(html)
        }

        static let labels = BlubberBubbleLabels(
            sending: "Wird gesendet",
            failed: "Nicht gesendet",
            retry: "Erneut senden",
            discard: "Verwerfen"
        )

        /// Channel opened at the unread divider, with a gap and the composer.
        public static func channel(text: Binding<String> = .constant("")) -> some View {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: Spacing.m) {
                        BlubberGapRow(
                            title: "Ältere Nachrichten laden",
                            periodText: "14. Mai bis 2. Juni",
                            isLoading: false
                        ) {}
                        self.foreign(
                            "Loretta Textor",
                            "Hat jemand die Folien von <strong>Kapitel 4</strong> schon?",
                            at: 180
                        )
                        BlubberMessageBubble(
                            authorName: nil,
                            body: self.body("Liegen im Dateibereich unter <em>Materialien</em>."),
                            timestamp: self.at(170),
                            isOwn: true,
                            labels: self.labels
                        )
                        self.unreadMessages()
                    }
                    .padding(.horizontal, Spacing.l)
                    .padding(.vertical, Spacing.m)
                }
                BlubberComposer(
                    text: text,
                    placeholder: "Nachricht an Mediävistik II",
                    sendTitle: "Senden"
                ) {}
            }
            .background(StudAppColor.background)
        }

        /// The messages below the unread divider.
        @ViewBuilder private static func unreadMessages() -> some View {
            BlubberUnreadDivider(text: "3 neue Nachrichten")
            self.foreign(
                "Alfred Mitschke",
                "Danke! Übungsblatt 3, Aufgabe 2(b) ist kniffliger als gedacht:"
                    + "<ul><li>Induktion</li><li>Randfall n = 0</li></ul>",
                at: 45
            )
            self.foreign(
                "Traugott Loos",
                "Treffen wir uns Mittwoch im Lernraum? <a href=\"https://studip.example.org/\">Raumplan</a>",
                at: 30
            )
            self.foreign(
                "Alfred Mitschke",
                "Bei mir läuft's so – vielleicht hilft euch das auch.",
                at: 5,
                withImage: true
            )
        }

        /// A message by someone else, with avatar placeholder and optional picture tile.
        private static func foreign(
            _ author: String,
            _ html: String,
            at minutesAgo: Double,
            withImage: Bool = false
        ) -> some View {
            BlubberMessageBubble(
                authorName: author,
                body: self.body(html),
                timestamp: self.at(minutesAgo),
                isOwn: false,
                labels: self.labels,
                avatar: AnyView(BlubberAvatar(name: author, image: nil)),
                media: withImage ? AnyView(BlubberImageTile(
                    state: .placeholder,
                    label: "Bild",
                    externalTitle: "Externes Bild – zum Öffnen tippen",
                    hint: "Öffnet das Bild im Browser",
                    action: {}
                )) : nil
            )
        }

        /// Own messages in every delivery state.
        public static func sendStates() -> some View {
            VStack(spacing: Spacing.m) {
                BlubberMessageBubble(
                    authorName: nil,
                    body: self.body("Bis morgen!"),
                    timestamp: self.at(3),
                    isOwn: true,
                    sendState: .sent,
                    labels: self.labels
                )
                BlubberMessageBubble(
                    authorName: nil,
                    body: self.body("Ich bring die Mitschrift mit."),
                    timestamp: self.at(1),
                    isOwn: true,
                    sendState: .sending,
                    labels: self.labels
                )
                BlubberMessageBubble(
                    authorName: nil,
                    body: self.body("Und die Übungsblätter."),
                    timestamp: self.at(0),
                    isOwn: true,
                    sendState: .failed,
                    labels: self.labels,
                    onRetry: {},
                    onDiscard: {}
                )
            }
            .padding(Spacing.l)
            .background(StudAppColor.background)
        }

        /// Conversation list: stream first, then direct chats, courses in
        /// their own colour, institutes last.
        public static func list() -> some View {
            ScrollView {
                VStack(spacing: Spacing.s) {
                    self.streamSection()
                    self.directChatSection()
                    self.courseSection()
                    self.instituteSection()
                }
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.l)
            }
            .background(StudAppColor.background)
        }

        @ViewBuilder private static func streamSection() -> some View {
            BlubberChannelSectionHeader(
                kind: .stream,
                title: "Öffentliche Kanäle",
                note: "Für alle an deiner Hochschule sichtbar"
            )
            BlubberChannelRow(
                name: "Globaler Blubber",
                kind: .stream,
                kindLabel: "Öffentlich",
                detailText: "Stud.IP-weiter Stream",
                previewText: "Tipp: Lernraum E022 ist heute frei.",
                lastActivity: self.at(60 * 50),
                unreadCount: 0,
                unreadA11yText: ""
            )
            BlubberChannelRow(
                name: "Blubber von Kira Striebitz",
                kind: .stream,
                kindLabel: "Öffentlich",
                previewText: "Mit Voranmeldung oder einfach hingehen?",
                lastActivity: self.at(60 * 60 * 26),
                unreadCount: 0,
                unreadA11yText: ""
            )
        }

        @ViewBuilder private static func directChatSection() -> some View {
            BlubberChannelSectionHeader(kind: .privateChat, title: "Direktchats")
            BlubberChannelRow(
                name: "Lerngruppe Algorithmen",
                kind: .privateChat,
                kindLabel: "Direktchat",
                detailText: "4 Personen",
                previewText: "Donnerstag passt mir gut.",
                lastActivity: self.at(90),
                unreadCount: 1,
                unreadA11yText: "1 ungelesene Nachricht"
            )
        }

        @ViewBuilder private static func courseSection() -> some View {
            BlubberChannelSectionHeader(kind: .course, title: "Veranstaltungen")
            BlubberChannelRow(
                name: "Mediävistik II",
                kind: .course,
                kindLabel: "Veranstaltung",
                detailText: "SoSe 2026",
                previewText: "Bei mir läuft's so – vielleicht hilft euch das auch.",
                lastActivity: self.at(5),
                unreadCount: 6,
                unreadA11yText: "6 ungelesene Nachrichten",
                tint: StudAppColor.courseGroupColor(3)
            )
            BlubberChannelRow(
                name: "Translation I",
                kind: .course,
                kindLabel: "Veranstaltung",
                detailText: "SoSe 2026",
                previewText: "Treffen wir uns vor der Vorlesung kurz vorm Hörsaal?",
                lastActivity: self.at(60 * 27),
                unreadCount: 0,
                unreadA11yText: "",
                tint: StudAppColor.courseGroupColor(6)
            )
        }

        @ViewBuilder private static func instituteSection() -> some View {
            BlubberChannelSectionHeader(kind: .institute, title: "Einrichtungen")
            BlubberChannelRow(
                name: "Institut für Germanistik",
                kind: .institute,
                kindLabel: "Einrichtung",
                previewText: "Sprechstunden der Woche hängen am Sekretariat aus.",
                lastActivity: self.at(60 * 30),
                unreadCount: 0,
                unreadA11yText: ""
            )
        }

        /// Gap row while the window is loading.
        public static func gapLoading() -> some View {
            BlubberGapRow(
                title: "Ältere Nachrichten laden",
                periodText: "14. Mai bis 2. Juni",
                isLoading: true
            ) {}
                .padding(Spacing.l)
                .background(StudAppColor.background)
        }

        /// Empty channel.
        public static func empty() -> some View {
            StudAppEmptyState(
                systemImage: "bubble.left.and.bubble.right",
                title: "Noch keine Nachrichten",
                description: "Schreib die erste Nachricht in diesen Kanal."
            )
            .background(StudAppColor.background)
        }
    }
#endif
