import SwiftUI
import AppKit
import GradeCalculatorCore
import GradeCalculatorSymbols

struct CourseNotebookView: View {
    @Bindable var store: GradeStore
    let course: Course

    @State private var textEdits: [WritableKeyPath<CourseNotebook, String>: (courseID: UUID, stored: String, draft: String)] = [:]
    @State private var copiedKey = false

    @State private var newLinkTitle = ""
    @State private var newLinkURL = ""
    @State private var newLinkCategory: CourseResourceCategory = .lms

    @State private var newMateName = ""
    @State private var newMateID = ""
    @State private var newMateRole = ""
    @State private var newMateContact = ""

    var body: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
            enrollmentAndLinksCard
            teamAndMembersCard
            notesCard
        }
    }

    private var enrollmentAndLinksCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            AppSymbolLabel(store.L("Mã ghi danh & Liên kết nhanh", "Enrollment Key & Quick Links"), symbol: "spiralbound.book.tabs")
                .font(.headline)

            HStack(spacing: DesignTokens.spaceS) {
                TextField(
                    store.L("Mã ghi danh (Enrollment Key)", "Enrollment Key"),
                    text: notebookBinding(\.enrollmentKey),
                    prompt: Text(store.L("VD: FIT2026-KEY", "e.g. FIT2026-KEY"))
                )
                .textFieldStyle(.roundedBorder)

                Button {
                    let key = currentNotebook.enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(key, forType: .string)
                    copiedKey = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        copiedKey = false
                    }
                } label: {
                    Label(
                        copiedKey ? store.L("Đã sao chép", "Copied") : store.L("Sao chép", "Copy"),
                        systemImage: copiedKey ? "checkmark" : "doc.on.doc"
                    )
                }
                .buttonStyle(.bordered)
                .disabled(currentNotebook.enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            if currentNotebook.links.isEmpty {
                Text(store.L("Chưa có liên kết LMS, Drive hoặc tài liệu nào.", "No LMS, Drive, or document links yet."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(currentNotebook.links) { link in
                        HStack(spacing: DesignTokens.spaceS) {
                            AppSymbolImage(link.resolvedSymbolName)
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 20)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(link.title.isEmpty ? link.category.localizedTitle(for: store.language) : link.title)
                                    .font(.callout.weight(.medium))
                                Text(link.urlString)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }

                            Spacer()

                            if let url = URL(string: link.urlString) {
                                Link(destination: url) {
                                    Label(store.L("Mở", "Open"), systemImage: "arrow.up.right.square")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }

                            Button(role: .destructive) {
                                guard var updated = store.course(for: course.id)?.notebook else { return }
                                updated.links.removeAll { $0.id == link.id }
                                store.updateCourseNotebook(courseID: course.id, notebook: updated)
                            } label: {
                                Label(store.L("Xóa liên kết", "Delete Link"), systemImage: "trash")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(8)
                        .macInnerRowSurface()
                    }
                }
            }

            HStack(spacing: DesignTokens.spaceS) {
                Picker(store.L("Loại", "Category"), selection: $newLinkCategory) {
                    ForEach(CourseResourceCategory.allCases) { cat in
                        Text(cat.localizedTitle(for: store.language)).tag(cat)
                    }
                }
                .labelsHidden()
                .frame(width: 130)

                TextField(store.L("Tên liên kết", "Link Title"), text: $newLinkTitle)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 150)

                AppSymbolImage(CourseResourceLink.resolvedSymbolName(for: newLinkURL, category: newLinkCategory))
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                TextField("https://...", text: $newLinkURL)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addLink)

                Button(store.L("Thêm", "Add"), action: addLink)
                    .buttonStyle(.bordered)
                    .disabled(newLinkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .macSurfaceCard()
    }

    private var teamAndMembersCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Nhóm / Clan & Thành viên", "Team / Clan & Members"), systemImage: "person.3")
                .font(.headline)

            TextField(
                store.L("Tên nhóm / Clan", "Team / Clan Name"),
                text: notebookBinding(\.teamName),
                prompt: Text(store.L("VD: Nhóm 04, Clan Phoenix", "e.g. Group 04, Team Alpha"))
            )
            .textFieldStyle(.roundedBorder)

            if !currentNotebook.teammates.isEmpty {
                VStack(spacing: 6) {
                    ForEach(currentNotebook.teammates) { mate in
                        HStack(spacing: DesignTokens.spaceS) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(mate.name)
                                        .font(.callout.weight(.medium))
                                    if !mate.studentID.isEmpty {
                                        Text(mate.studentID)
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                    if !mate.role.isEmpty {
                                        Text(mate.role)
                                            .font(.caption.weight(.medium))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.primary.opacity(0.07), in: Capsule())
                                    }
                                }
                                if !mate.contact.isEmpty {
                                    Text(mate.contact)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                guard var updated = store.course(for: course.id)?.notebook else { return }
                                updated.teammates.removeAll { $0.id == mate.id }
                                store.updateCourseNotebook(courseID: course.id, notebook: updated)
                            } label: {
                                Label(store.L("Xóa thành viên", "Delete Member"), systemImage: "trash")
                                    .labelStyle(.iconOnly)
                            }
                            .buttonStyle(.borderless)
                        }
                        .padding(8)
                        .macInnerRowSurface()
                    }
                }
            }

            HStack(spacing: DesignTokens.spaceS) {
                TextField(store.L("Họ tên", "Name"), text: $newMateName)
                    .textFieldStyle(.roundedBorder)
                TextField(store.L("MSSV", "ID"), text: $newMateID)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField(store.L("Vai trò", "Role"), text: $newMateRole)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 110)
                TextField(store.L("Liên hệ", "Contact"), text: $newMateContact)
                    .textFieldStyle(.roundedBorder)
                Button(store.L("Thêm", "Add"), action: addTeammate)
                    .buttonStyle(.bordered)
                    .disabled(newMateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .macSurfaceCard()
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            AppSymbolLabel(store.L("Ghi chú đề cương & môn học", "Syllabus & Course Notes"), symbol: "book.and.pencil")
                .font(.headline)

            ZStack(alignment: .topLeading) {
                TextEditor(text: notebookBinding(\.notes))
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 140)
                    .padding(8)

                if currentNotebook.notes.isEmpty {
                    Text(store.L("Ghi chú đề cương, tiêu chí chấm điểm, lịch kiểm tra hoặc dặn dò của giảng viên…", "Write syllabus notes, grading criteria, quiz dates, or instructor reminders…"))
                        .font(.body)
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 10)
                        .allowsHitTesting(false)
                }
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: DesignTokens.radiusM, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.5)
            }
        }
        .macSurfaceCard()
    }

    private var currentNotebook: CourseNotebook {
        store.course(for: course.id)?.notebook ?? course.notebook
    }

    private func notebookBinding(_ keyPath: WritableKeyPath<CourseNotebook, String>) -> Binding<String> {
        Binding(
            get: {
                let stored = currentNotebook[keyPath: keyPath]
                if let edit = textEdits[keyPath], edit.courseID == course.id, edit.stored == stored {
                    return edit.draft
                }
                return stored
            },
            set: { value in
                guard var updated = store.course(for: course.id)?.notebook else { return }
                updated[keyPath: keyPath] = value
                store.updateCourseNotebook(courseID: course.id, notebook: updated)
                if let stored = store.course(for: course.id)?.notebook[keyPath: keyPath] {
                    textEdits[keyPath] = (course.id, stored, value)
                }
            }
        )
    }

    private func addLink() {
        let cleanURL = newLinkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        guard var updated = store.course(for: course.id)?.notebook else { return }
        let title = newLinkTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.links.append(CourseResourceLink(
            title: title.isEmpty ? newLinkCategory.localizedTitle(for: store.language) : title,
            urlString: cleanURL,
            category: newLinkCategory,
            updatedAt: Date()
        ))
        store.updateCourseNotebook(courseID: course.id, notebook: updated)
        newLinkTitle = ""
        newLinkURL = ""
    }

    private func addTeammate() {
        let cleanName = newMateName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        guard var updated = store.course(for: course.id)?.notebook else { return }
        updated.teammates.append(CourseTeammate(
            name: cleanName,
            studentID: newMateID.trimmingCharacters(in: .whitespacesAndNewlines),
            role: newMateRole.trimmingCharacters(in: .whitespacesAndNewlines),
            contact: newMateContact.trimmingCharacters(in: .whitespacesAndNewlines),
            updatedAt: Date()
        ))
        store.updateCourseNotebook(courseID: course.id, notebook: updated)
        newMateName = ""
        newMateID = ""
        newMateRole = ""
        newMateContact = ""
    }
}
