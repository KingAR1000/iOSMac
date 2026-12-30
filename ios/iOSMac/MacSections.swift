import SwiftUI

/// A Mac's snapshots: take one before something risky, and go back if it went wrong.
struct SnapshotsSection: View {
    let mac: VirtualMac
    @ObservedObject private var machines = Machines.shared
    @State private var list: [Snapshot] = []
    @State private var naming = false
    @State private var renaming: Snapshot?
    @State private var name = ""
    @State private var restoring: Snapshot?
    @State private var deleting: Snapshot?

    var body: some View {
        DeskHeading("Snapshots")
        VStack(spacing: 0) {
            ForEach(list) { s in
                HStack(spacing: 12) {
                    thumbnail(s)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.system(size: 16, weight: .medium)).lineLimit(1)
                        Text(s.date.formatted(date: .abbreviated, time: .shortened)).font(.system(size: 13)).foregroundStyle(Desk.dim)
                    }
                    Spacer()
                    Menu {
                        Button("Go Back to This", systemImage: "arrow.uturn.backward") { restoring = s }
                        Button("Rename…", systemImage: "pencil") { name = s.name; renaming = s }
                        Button("Delete", systemImage: "trash", role: .destructive) { deleting = s }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.system(size: 19)).foregroundStyle(Desk.accentLight)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("What to do with \(s.name)")
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .padding(.vertical, 8)
                Rectangle().fill(Desk.hairline).frame(height: 0.5)
            }
            Button { name = ""; naming = true } label: {
                HStack {
                    Text("Take a Snapshot").font(.system(size: 16)).foregroundStyle(Desk.accentLight)
                    Spacer()
                    if machines.working != nil { ProgressView().controlSize(.small) } else { Image(systemName: "camera.on.rectangle").foregroundStyle(Desk.accentLight) }
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            Text("The Mac as it is now, to go back to. It is made at once and takes no room until the Mac's disk changes; then it keeps the old parts, so delete the ones you no longer need.")
                .font(.system(size: 13)).foregroundStyle(Desk.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 17)
                .padding(.bottom, 14)
        }
        .disabled(machines.working != nil)
        .deskCard()
        .onAppear(perform: refresh)
        .alert("New Snapshot", isPresented: $naming) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Take") {
                let title = name.trimmingCharacters(in: .whitespaces)
                Task { await machines.takeSnapshot(of: mac, name: title.isEmpty ? "Snapshot \(list.count + 1)" : title); refresh() }
            }
        }
        .alert("Rename Snapshot", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Rename") {
                let title = name.trimmingCharacters(in: .whitespaces)
                if let s = renaming, !title.isEmpty { try? machines.snapshots(of: mac).retitle(s, as: title) }
                refresh()
            }
        }
        .confirmationDialog("Go back to \(restoring?.name ?? "")?", isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }),
                            titleVisibility: .visible, presenting: restoring) { s in
            Button("Take a Snapshot of Now First") {
                Task {
                    await machines.takeSnapshot(of: mac, name: "Before going back to \(s.name)")
                    if machines.lastError == nil { await machines.restore(s, to: mac) }
                    refresh()
                }
            }
            Button("Go Back", role: .destructive) { Task { await machines.restore(s, to: mac); refresh() } }
        } message: { _ in
            Text("Everything that changed on \(mac.name) since then is lost, unless you take a snapshot of now first.")
        }
        .confirmationDialog("Delete \(deleting?.name ?? "")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { s in
            Button("Delete", role: .destructive) { Task { await machines.deleteSnapshot(s, of: mac); refresh() } }
        } message: { _ in Text("The Mac itself stays as it is.") }
    }

    @ViewBuilder private func thumbnail(_ s: Snapshot) -> some View {
        PreviewImage(file: machines.snapshots(of: mac).preview(s))
            .frame(width: 64, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func refresh() { list = machines.snapshots(of: mac).all() }
}

/// Ports of this device that lead to the Mac's: SSH into it, or open what it serves in Safari here.
struct PortsSection: View {
    @Binding var forwards: [PortForward]
    @State private var adding = false

    var body: some View {
        DeskHeading("Ports")
        VStack(spacing: 0) {
            ForEach(forwards) { f in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PortForward.name(ofMacPort: f.macPort) ?? "Port \(String(f.macPort))").font(.system(size: 16, weight: .medium))
                        Text("\(f.lan ? "This \(Device.name)'s address" : "localhost"):\(String(f.devicePort)) → the Mac's \(String(f.macPort))")
                            .font(.system(size: 13)).foregroundStyle(Desk.dim)
                    }
                    Spacer()
                    Button { forwards.removeAll { $0.id == f.id } } label: {
                        Image(systemName: "trash").font(.system(size: 15, weight: .medium)).foregroundStyle(Desk.dim)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Remove port \(String(f.devicePort))")
                }
                .padding(.leading, 17)
                .padding(.trailing, 6)
                .padding(.vertical, 6)
                Rectangle().fill(Desk.hairline).frame(height: 0.5)
            }
            Button { adding = true } label: {
                HStack {
                    Text("Open a Port to the Mac…").font(.system(size: 16)).foregroundStyle(Desk.accentLight)
                    Spacer()
                    Image(systemName: "network").foregroundStyle(Desk.accentLight)
                }
                .padding(.horizontal, 17)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .disabled(forwards.count >= PortForward.limit)
            Text("Reach the Mac from other apps on this \(Device.name), or from your network. For SSH, turn on Remote Login in the Mac's System Settings, Sharing. Changes apply the next time this Mac starts.")
                .font(.system(size: 13)).foregroundStyle(Desk.dim)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 17)
                .padding(.bottom, 14)
        }
        .deskCard()
        .sheet(isPresented: $adding) { AddPortView(all: forwards) { forwards.append($0) } }
    }
}

private struct AddPortView: View {
    let all: [PortForward]
    let add: (PortForward) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var macPort = "22"
    @State private var devicePort = "2222"
    @State private var lan = false

    private var rule: PortForward { PortForward(devicePort: Int(devicePort) ?? 0, macPort: Int(macPort) ?? 0, lan: lan) }

    var body: some View {
        NavigationStack {
            Form {
                Section("For") {
                    ForEach(PortForward.suggestions) { s in
                        Button {
                            macPort = String(s.macPort)
                            devicePort = String(s.devicePort)
                        } label: {
                            HStack {
                                Text(s.name).foregroundStyle(Desk.text)
                                Spacer()
                                if macPort == String(s.macPort) { Image(systemName: "checkmark").foregroundStyle(Desk.accentLight) }
                            }
                        }
                    }
                }
                Section {
                    LabeledContent("The Mac's port") { TextField("22", text: $macPort).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    LabeledContent("This \(Device.name)'s port") { TextField("2222", text: $devicePort).keyboardType(.numberPad).multilineTextAlignment(.trailing) }
                    Toggle("Open to the local network", isOn: $lan)
                } footer: {
                    Text(rule.problem(among: all) ?? (lan
                        ? "Anyone on the same network can reach this port of the Mac. Give its account a good password."
                        : "Only apps on this \(Device.name) can reach it, at localhost:\(devicePort)."))
                }
            }
            .navigationTitle("Open a Port")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { add(rule); dismiss() }.disabled(rule.problem(among: all) != nil)
                }
            }
        }
    }
}

/// A picture from a file, read once and off the main thread, and again when the file changes.
struct PreviewImage: View {
    let file: URL
    var symbolSize: CGFloat = 18
    @State private var image: UIImage?
    @State private var seen: Date?

    var body: some View {
        ZStack {
            Desk.raised.opacity(0.5)
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "macwindow.on.rectangle").font(.system(size: symbolSize, weight: .light)).foregroundStyle(Desk.faint)
            }
        }
        .task(id: file) {
            image = nil
            seen = nil
            while !Task.isCancelled {
                let written = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
                if written != seen {
                    seen = written
                    let path = file.path
                    image = await Task.detached { UIImage(contentsOfFile: path)?.preparingForDisplay() }.value
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }
}
