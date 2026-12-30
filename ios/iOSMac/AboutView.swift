import SwiftUI

/// What iOSMac is and whose work it is.
struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] as? String ?? "?") (\(info["CFBundleVersion"] as? String ?? "?"))"
    }

    private struct Work: Identifiable {
        let name: String, what: String, link: String
        var id: String { name }
    }

    private let works = [
        Work(name: "Husk", what: "JIT setup, pairing and logging. By Leviidev.", link: "https://github.com/Leviidev/Husk"),
        Work(name: "StikJIT / StikDebug", what: "The debugger that turns JIT on. MPL-2.0.", link: "https://github.com/StephenDev0/StikDebug"),
        Work(name: "idevice", what: "Talking to iOS's own services. MIT.", link: "https://github.com/jkcoxson/idevice"),
        Work(name: "libimobiledevice", what: "usbmuxd, idevicerestore, libirecovery and libplist, which install macOS.", link: "https://libimobiledevice.org"),
        Work(name: "libslirp", what: "The Mac's network.", link: "https://gitlab.freedesktop.org/slirp/libslirp"),
        Work(name: "QEMU", what: "A reference for the virtual Mac's hardware.", link: "https://www.qemu.org"),
    ]

    var body: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(systemName: "macwindow").font(.system(size: 44, weight: .light)).foregroundStyle(Desk.accentLight)
                    Text("iOSMac").font(.system(size: 28, weight: .bold))
                    Text("Version \(version)").font(.system(size: 14)).foregroundStyle(Desk.dim).textSelection(.enabled)
                    Text("macOS on an iPhone or iPad.").font(.system(size: 15)).foregroundStyle(Desk.dim)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .listRowBackground(Desk.card)
            Section("Based on Henge") {
                Text("iOSMac is a fork of Henge by Leviidev. The emulator, the JIT, the virtual Mac and installing macOS on the device are Henge's work, and that of the people who contributed to it.")
                    .font(.system(size: 15))
                Link("Henge on GitHub", destination: URL(string: "https://github.com/Leviidev/Henge")!)
                Link("Everyone's credits", destination: URL(string: "https://github.com/KingAR1000/iOSMac/blob/main/CREDITS.md")!)
            }
            .listRowBackground(Desk.card)
            Section("With") {
                ForEach(works) { w in
                    Link(destination: URL(string: w.link)!) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(w.name).foregroundStyle(Desk.text)
                            Text(w.what).font(.footnote).foregroundStyle(Desk.dim)
                        }
                    }
                }
            }
            .listRowBackground(Desk.card)
            Section("Free software") {
                Text("iOSMac is free software under the GNU GPL, version 2 or later, and comes with no warranty. You may use, change and share it, with its source, under the same terms.")
                    .font(.footnote).foregroundStyle(.secondary)
                Link("Source code", destination: URL(string: "https://github.com/KingAR1000/iOSMac")!)
                Text("macOS, Mac, iPhone and iPad are trademarks of Apple Inc. iOSMac is not made or endorsed by Apple.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(Desk.card)
        }
        .scrollContentBackground(.hidden)
        .background(Desk.page)
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}
