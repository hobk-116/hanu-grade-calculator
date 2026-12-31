import SwiftUI
import UIKit
import GradeCalculatorCore
import GradeCalculatorSymbols

struct IOSCourseNotebookSection: View {
    @Bindable var store: GradeStore
    let course: Course
    var isWideLayout: Bool = false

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
        if isWideLayout {
            HStack(alignment: .top, spacing: DesignTokens.spaceM) {
                VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                    enrollmentAndLinksCard
                    teamCard
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)

                notesCard
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        } else {
            VStack(alignment: .leading, spacing: DesignTokens.spaceM) {
                enrollmentAndLinksCard
                teamCard
                notesCard
            }
        }
    }

    private var enrollmentAndLinksCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            AppSymbolLabel(store.L("Mã ghi danh & Liên kết", "Enrollment Key & Links"), symbol: "spiralbound.book.tabs")
                .font(.headline)

            HStack(spacing: DesignTokens.spaceS) {
                TextField(store.L("Mã ghi danh (Key)", "Enrollment Key"), text: notebookBinding(\.enrollmentKey))
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 44)
                    .accessibilityLabel(store.L("Mã ghi danh", "Enrollment Key"))

                Button {
                    let key = currentNotebook.enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { return }
                    UIPasteboard.general.string = key
                    copiedKey = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(2))
                        copiedKey = false
                    }
                } label: {
                    Label(
                        copiedKey ? store.L("Đã chép", "Copied") : store.L("Chép", "Copy"),
                        systemImage: copiedKey ? "checkmark" : "doc.on.doc"
                    )
                    .frame(minWidth: 44, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .disabled(currentNotebook.enrollmentKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            ForEach(currentNotebook.links) { link in
                HStack(spacing: DesignTokens.spaceS) {
                    AppSymbolImage(link.resolvedSymbolName)
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(link.title.isEmpty ? link.category.localizedTitle(for: store.language) : link.title)
                            .font(.subheadline.weight(.medium))
                        Text(link.urlString)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if let url = URL(string: link.urlString) {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right.square")
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    Button(role: .destructive) {
                        guard var updated = store.course(for: course.id)?.notebook else { return }
                        updated.links.removeAll { $0.id == link.id }
                        store.updateCourseNotebook(courseID: course.id, notebook: updated)
                    } label: {
                        Image(systemName: "trash")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .accessibilityLabel(store.L("Xóa liên kết \(link.title)", "Delete link \(link.title)"))
                }
            }

            VStack(spacing: DesignTokens.spaceS) {
                LabeledContent(store.L("Loại liên kết", "Link Type")) {
                Picker(store.L("Loại liên kết", "Link Type"), selection: $newLinkCategory) {
                    ForEach(CourseResourceCategory.allCases) { cat in
                        Text(cat.localizedTitle(for: store.language)).tag(cat)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                }

                TextField(store.L("Tên liên kết", "Link Title"), text: $newLinkTitle)
                    .accessibilityLabel(store.L("Tên liên kết", "Link Title"))
                    .textFieldStyle(.roundedBorder)

                HStack {
                    AppSymbolImage(CourseResourceLink.resolvedSymbolName(for: newLinkURL, category: newLinkCategory))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 22)
                    TextField("https://...", text: $newLinkURL)
                        .accessibilityLabel(store.L("Địa chỉ liên kết", "Link URL"))
                        .textFieldStyle(.roundedBorder)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(store.L("Thêm", "Add"), action: addLink)
                        .buttonStyle(.borderedProminent)
                        .disabled(newLinkURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var teamCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Nhóm / Clan & Thành viên", "Team / Clan & Members"), systemImage: "person.3")
                .font(.headline)

            TextField(store.L("Tên nhóm / Clan", "Team / Clan Name"), text: notebookBinding(\.teamName))
                .accessibilityLabel(store.L("Tên nhóm / Clan", "Team / Clan Name"))
                .textFieldStyle(.roundedBorder)

            ForEach(currentNotebook.teammates) { mate in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mate.name)
                            .font(.subheadline.weight(.medium))
                        let subParts = [mate.studentID, mate.role, mate.contact].filter { !$0.isEmpty }
                        if !subParts.isEmpty {
                            SeparatedMetaLine(parts: subParts, color: .secondary)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        guard var updated = store.course(for: course.id)?.notebook else { return }
                        updated.teammates.removeAll { $0.id == mate.id }
                        store.updateCourseNotebook(courseID: course.id, notebook: updated)
                    } label: {
                        Image(systemName: "trash")
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.red)
                    .accessibilityLabel(store.L("Xóa thành viên \(mate.name)", "Delete member \(mate.name)"))
                }
            }

            VStack(spacing: DesignTokens.spaceS) {
                HStack {
                    TextField(store.L("Họ tên", "Name"), text: $newMateName)
                        .accessibilityLabel(store.L("Họ tên", "Name"))
                        .textFieldStyle(.roundedBorder)
                    TextField(store.L("MSSV", "ID"), text: $newMateID)
                        .accessibilityLabel(store.L("MSSV", "ID"))
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    TextField(store.L("Vai trò", "Role"), text: $newMateRole)
                        .accessibilityLabel(store.L("Vai trò", "Role"))
                        .textFieldStyle(.roundedBorder)
                    TextField(store.L("Liên hệ", "Contact"), text: $newMateContact)
                        .accessibilityLabel(store.L("Liên hệ", "Contact"))
                        .textFieldStyle(.roundedBorder)
                    Button(store.L("Thêm", "Add"), action: addTeammate)
                        .buttonStyle(.borderedProminent)
                        .disabled(newMateName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceS) {
            AppSymbolLabel(store.L("Ghi chú đề cương & môn học", "Syllabus & Notes"), symbol: "book.and.pencil")
                .font(.headline)

            TextEditor(text: notebookBinding(\.notes))
                .accessibilityLabel(store.L("Ghi chú đề cương & môn học", "Syllabus & Notes"))
                .frame(minHeight: isWideLayout ? 300 : 140)
                .padding(6)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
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
