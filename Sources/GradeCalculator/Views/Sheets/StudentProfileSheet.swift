import SwiftUI
import GradeCalculatorCore

struct StudentProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: GradeStore

    @State private var fullName: String
    @State private var studentID: String
    @State private var className: String
    @State private var defaultTrackID: String?

    init(store: GradeStore) {
        self.store = store
        let profile = store.data.studentProfile
        _fullName = State(initialValue: profile.fullName)
        _studentID = State(initialValue: profile.studentID)
        _className = State(initialValue: profile.className)
        _defaultTrackID = State(initialValue: profile.defaultDepartmentTrackID)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(store.L("Hồ sơ sinh viên", "Student Profile"))
                    .font(.headline)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)

            Divider()

            Form {
                Section(store.L("Thông tin cá nhân", "Personal Info")) {
                    TextField(
                        store.L("Họ và tên", "Full Name"),
                        text: $fullName,
                        prompt: Text(store.L("Nguyễn Văn A", "Full name"))
                    )
                    TextField(
                        store.L("Mã sinh viên", "Student ID"),
                        text: $studentID,
                        prompt: Text("2201040001")
                    )
                    TextField(
                        store.L("Lớp hành chính", "Class"),
                        text: $className,
                        prompt: Text("2C-22")
                    )
                }

                Section(store.L("Hệ thời gian biểu mặc định", "Default Shift Schedule")) {
                    Picker(store.L("Khoa / Hệ ca học", "Department Track"), selection: $defaultTrackID) {
                        Text(store.L("Chưa chọn", "Not Set")).tag(Optional<String>.none)
                        ForEach(store.data.shiftSchedules) { track in
                            Text(track.name).tag(Optional(track.id))
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                Spacer()
                Button(store.L("Hủy", "Cancel")) { dismiss() }
                    .keyboardShortcut(.cancelAction)

                Button(store.L("Lưu", "Save")) {
                    store.updateStudentProfile(StudentProfile(
                        fullName: fullName,
                        studentID: studentID,
                        className: className,
                        defaultDepartmentTrackID: defaultTrackID,
                        updatedAt: Date()
                    ))
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .frame(width: 440, height: 340)
    }
}
