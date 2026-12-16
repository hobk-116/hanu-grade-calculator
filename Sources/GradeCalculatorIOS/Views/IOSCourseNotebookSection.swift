import SwiftUI
import UIKit
import GradeCalculatorCore

struct IOSCourseNotebookSection: View {
    @Bindable var store: GradeStore
    let course: Course

    @State private var enrollmentKeyDraft = ""
    @State private var teamNameDraft = ""
    @State private var notesDraft = ""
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
            teamCard
            notesCard
        }
        .onAppear { syncDrafts() }
        .onChange(of: course.id) { _, _ in syncDrafts() }
    }

    private var enrollmentAndLinksCard: some View {
        VStack(alignment: .leading, spacing: DesignTokens.spaceSM) {
            Label(store.L("Mã ghi danh & Liên kết", "Enrollment Key & Links"), systemImage: "link")
                .font(.headline)

            HStack(spacing: DesignTokens.spaceS) {
                TextField(store.L("Mã ghi danh (Key)", "Enrollment Key"), text: $enrollmentKeyDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(minHeight: 44)
                    .accessibilityLabel(store.L("Mã ghi danh", "Enrollment Key"))
                    .onChange(of: enrollmentKeyDraft) { _, _ in commitTextFields() }

                Button {
                    let key = enrollmentKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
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
                .disabled(enrollmentKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            Divider()

            ForEach(course.notebook.links) { link in
                HStack(spacing: DesignTokens.spaceS) {
                    Image(systemName: link.category.sfSymbol)
                        .foregroundStyle(Color.accentColor)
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
                        var updated = course.notebook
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

            TextField(store.L("Tên nhóm / Clan", "Team / Clan Name"), text: $teamNameDraft)
                .accessibilityLabel(store.L("Tên nhóm / Clan", "Team / Clan Name"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: teamNameDraft) { _, _ in commitTextFields() }

            ForEach(course.notebook.teammates) { mate in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mate.name)
                            .font(.subheadline.weight(.medium))
                        let sub = [mate.studentID, mate.role, mate.contact].filter { !$0.isEmpty }.joined(separator: " · ")
                        if !sub.isEmpty {
                            Text(sub)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Button(role: .destructive) {
                        var updated = course.notebook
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
            Label(store.L("Ghi chú đề cương & môn học", "Syllabus & Notes"), systemImage: "note.text")
                .font(.headline)

            TextEditor(text: $notesDraft)
                .accessibilityLabel(store.L("Ghi chú đề cương & môn học", "Syllabus & Notes"))
                .frame(minHeight: 140)
                .padding(6)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: .rect(cornerRadius: DesignTokens.radiusM))
                .onChange(of: notesDraft) { _, _ in commitTextFields() }
        }
        .padding(DesignTokens.spaceM)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private func syncDrafts() {
        enrollmentKeyDraft = course.notebook.enrollmentKey
        teamNameDraft = course.notebook.teamName
        notesDraft = course.notebook.notes
    }

    private func commitTextFields() {
        var updated = course.notebook
        updated.enrollmentKey = enrollmentKeyDraft
        updated.teamName = teamNameDraft
        updated.notes = notesDraft
        guard updated.enrollmentKey != course.notebook.enrollmentKey ||
              updated.teamName != course.notebook.teamName ||
              updated.notes != course.notebook.notes else { return }
        store.updateCourseNotebook(courseID: course.id, notebook: updated)
    }

    private func addLink() {
        let cleanURL = newLinkURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanURL.isEmpty else { return }
        var updated = course.notebook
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
        var updated = course.notebook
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
