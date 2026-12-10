import SwiftUI
import CallKit

struct ContentView: View {
    @State private var isBlockingEnabled: Bool = PhoneFilter.isBlockingEnabled()
    @State private var inputNumber: String = ""
    @State private var blockedList: [BlockRule] = PhoneFilter.getRules()
    @State private var statusMessage: String = ""
    @State private var isSyncing: Bool = false

    private var extensionIdentifier: String {
        let mainBundleId = Bundle.main.bundleIdentifier ?? "com.jixi.callblocker"
        return "\(mainBundleId).CallBlockerExtension"
    }

    var body: some View {
        VStack(spacing: 14) {
            Text("CallBlocker")
                .font(.title2.bold())

            Toggle("Bật chặn cuộc gọi", isOn: $isBlockingEnabled)
                .font(.headline)
                .onChange(of: isBlockingEnabled) { newValue in
                    PhoneFilter.setBlockingEnabled(newValue)
                    reloadData()
                }

            TextField("Nhập đầu số (VD: 02873) hoặc số đầy đủ", text: $inputNumber)
                .keyboardType(.phonePad)
                .textFieldStyle(.roundedBorder)

            HStack(spacing: 10) {
                Button("Tự điền") {
                    if let clip = UIPasteboard.general.string {
                        let digits = clip.filter { $0.isNumber }
                        if !digits.isEmpty {
                            inputNumber = digits
                        } else {
                            statusMessage = "Clipboard không có số điện thoại"
                        }
                    } else {
                        statusMessage = "Clipboard trống"
                    }
                }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity)

                Button("Thêm") {
                    let res = PhoneFilter.addRule(inputNumber)
                    if res.success {
                        inputNumber = ""
                        reloadData()
                    } else {
                        statusMessage = res.error ?? "Số điện thoại không hợp lệ"
                    }
                }
                .buttonStyle(.borderedProminent)
                .frame(maxWidth: .infinity)
            }

            Button(isSyncing ? "Đang đồng bộ với iOS..." : "Đồng bộ danh sách chặn với iOS") {
                reloadData()
            }
            .buttonStyle(.bordered)
            .disabled(isSyncing)
            .frame(maxWidth: .infinity)

            if !statusMessage.isEmpty {
                Text(statusMessage)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack {
                Text("Quy tắc đang chặn (\(blockedList.count)):")
                    .font(.headline)
                Spacer()
                Text("Tổng: \(PhoneFilter.totalBlockedCount()) số")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            List {
                ForEach(blockedList) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.displayText)
                                .font(.body)
                            Text(rule.isPrefix ? "Chặn toàn bộ đầu số" : "Chặn số cụ thể")
                                .font(.caption2)
                                .foregroundColor(rule.isPrefix ? .orange : .secondary)
                        }
                        Spacer()
                        Button(action: {
                            PhoneFilter.removeRule(rule)
                            reloadData()
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.red)
                                .font(.title3)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .listStyle(.plain)

            Text("Tạo bởi: Thanh Nhã")
                .font(.footnote)
                .foregroundColor(.gray)
        }
        .padding()
        .onAppear {
            reloadData()
        }
    }

    private func reloadData() {
        blockedList = PhoneFilter.getRules()

        guard PhoneFilter.isAppGroupAvailable() else {
            statusMessage = "Lỗi App Group: Chưa nhận diện được group.com.jixi.callblocker"
            return
        }

        isSyncing = true
        CXCallDirectoryManager.sharedInstance.reloadExtension(
            withIdentifier: extensionIdentifier
        ) { error in
            DispatchQueue.main.async {
                isSyncing = false
                if let error = error {
                    statusMessage = "Chưa đồng bộ được: Vào Cài đặt > Điện thoại > Chặn cuộc gọi & Nhận diện và bật CallBlocker (\(error.localizedDescription))"
                } else {
                    let extCount = PhoneFilter.getLastExtensionSyncCount()
                    if isBlockingEnabled {
                        statusMessage = "Đã đồng bộ thành công (Extension nạp \(extCount) số)"
                    } else {
                        statusMessage = "Đã tạm tắt chặn cuộc gọi"
                    }
                }
            }
        }
    }
}
