import SwiftUI

struct LoginView: View {
    @State var vm: LoginViewModel
    let onSuccess: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Text("PulseTick")
                .font(.largeTitle)
                .bold()

            TextField("Username", text: $vm.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textFieldStyle(.roundedBorder)

            SecureField("Password", text: $vm.password)
                .textFieldStyle(.roundedBorder)

            if let err = vm.errorText {
                Text(err)
                    .foregroundStyle(.red)
                    .font(.footnote)
            }

            Button {
                Task {
                    let ok = await vm.login()
                    if ok { onSuccess() }
                }
            } label: {
                if vm.isLoading {
                    ProgressView()
                } else {
                    Text("Login")
                        .frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(vm.isLoading)

            Spacer()
        }
        .padding()
    }
}

