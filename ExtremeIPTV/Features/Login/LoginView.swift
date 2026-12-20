import SwiftUI

/// Sign-in screen. Used on first launch, and as a sheet from Settings to add another login.
struct LoginView: View {
    var isAdding = false

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var username = ""
    @State private var password = ""
    @State private var name = ""
    @State private var showPassword = false
    @State private var working = false
    @State private var errorText: String?
    @FocusState private var focus: Field?

    private enum Field { case server, username, password, name }

    var body: some View {
        NavigationStack {
            Form {
                if !isAdding {
                    Section {
                        header
                    }
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("Server", text: $server, prompt: Text("Server (e.g. http://example.com:8080)"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .focused($focus, equals: .server)
                        .submitLabel(.next)
                        .onSubmit { focus = .username }

                    TextField("Username", text: $username, prompt: Text("Username"))
                        .textContentType(.username)
                        .focused($focus, equals: .username)
                        .submitLabel(.next)
                        .onSubmit { focus = .password }

                    HStack {
                        Group {
                            if showPassword {
                                TextField("Password", text: $password, prompt: Text("Password"))
                            } else {
                                SecureField("Password", text: $password, prompt: Text("Password"))
                            }
                        }
                        .textContentType(.password)
                        .focused($focus, equals: .password)
                        .submitLabel(.next)
                        .onSubmit { focus = .name }

                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .foregroundStyle(Color.xDim)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel(showPassword ? "Hide password" : "Show password")
                    }

                    TextField("Name", text: $name, prompt: Text("Name for this login (optional)"))
                        .focused($focus, equals: .name)
                        .submitLabel(.go)
                        .onSubmit { Task { await signIn() } }
                } header: {
                    Text("Your IPTV login")
                } footer: {
                    Text("Use the details your IPTV provider gave you. They are kept only on this iPhone, in the Keychain.")
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.xError)
                    }
                }

                Section {
                    Button {
                        Task { await signIn() }
                    } label: {
                        HStack(spacing: 10) {
                            Spacer()
                            if working {
                                ProgressView()
                                Text("Connecting…")
                            } else {
                                Text("Sign in").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(working)
                }
            }
            .xScreenBackground()
            .navigationTitle(isAdding ? "Add login" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if isAdding {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
            }
        }
    }

    private var header: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.fill")
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(LinearGradient(colors: [Color(hex: 0x4FA8F5), Color(hex: 0x6B7CF5)],
                                                startPoint: .topLeading, endPoint: .bottomTrailing))
                .accessibilityHidden(true)
            Text("Extreme IPTV")
                .font(.largeTitle.bold())
                .foregroundStyle(Color.xAccent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
    }

    private func signIn() async {
        guard !working else { return }
        focus = nil
        errorText = nil
        working = true
        defer { working = false }
        do {
            try await model.addLogin(name: name, server: server, username: username, password: password)
            if isAdding { dismiss() }
        } catch {
            let msg = friendlyMessage(error)
            errorText = msg
            // Typos and wrong passwords are not worth logging; connection problems are
            let userMistake = error is LoginFormError || (error as? XtreamError)?.isLoginRejected == true
            if !userMistake { ErrorLog.shared.record("Sign in: \(msg)") }
        }
    }
}
