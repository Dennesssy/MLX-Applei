import Foundation
import LocalAuthentication
import AuthenticationServices

/// Manages passkey authentication using LocalAuthentication and AuthenticationServices.
actor PasskeyManager {
    private let context = LAContext()
    private var is_authenticated = false

    enum PasskeyError: Error, LocalizedError {
        case notSupported
        case authenticationFailed
        case userCancelled
        case unknown

        var errorDescription: String? {
            switch self {
            case .notSupported:
                return "Passkey authentication is not supported on this device"
            case .authenticationFailed:
                return "Authentication failed. Please try again."
            case .userCancelled:
                return "Authentication was cancelled"
            case .unknown:
                return "An unknown error occurred"
            }
        }
    }

    /// Check if passkey authentication is available.
    func isPasskeyAvailable() -> Bool {
        var error: NSError?
        return context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
    }

    /// Authenticate using biometrics (Touch ID / Face ID).
    func authenticate() async throws -> Bool {
        guard isPasskeyAvailable() else {
            throw PasskeyError.notSupported
        }

        let reason = "Sign in to WkNNview"
        let localizedReason = "Use your passkey to sign in"

        do {
            let success = try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: localizedReason
            )

            if success {
                is_authenticated = true
                return true
            } else {
                throw PasskeyError.authenticationFailed
            }
        } catch LAError.userCancel {
            throw PasskeyError.userCancelled
        } catch LAError.userFallback {
            throw PasskeyError.userCancelled
        } catch {
            throw PasskeyError.authenticationFailed
        }
    }

    /// Check if user is currently authenticated.
    func isAuthenticated() -> Bool {
        return is_authenticated
    }

    /// Logout and reset authentication state.
    func logout() {
        is_authenticated = false
    }
}

/// WebAuthn credential manager for federated identity flows.
class WebAuthnManager: NSObject {
    static let shared = WebAuthnManager()

    private override init() {}

    /// Create a new passkey credential.
    func createCredential(relyingPartyId: String, userId: Data, userName: String) async throws -> ASPublicKeyCredentialDescriptor {
        let platformProvider = ASAuthorizationPlatformPublicKeyCredentialProvider(relyingPartyIdentifier: relyingPartyId)

        let credentialCreationRequest = platformProvider.createCredentialRegistrationRequest(
            challenge: Data(randomData: 32),
            name: userName,
            userID: userId
        )

        let authorizationController = ASAuthorizationController(authorizationRequests: [credentialCreationRequest])
        authorizationController.delegate = self
        authorizationController.performRequests()

        // Note: In a real implementation, you'd need to handle the delegate callbacks
        // This is a simplified version for the package structure
        throw NSError(domain: "WebAuthn", code: -1, userInfo: [NSLocalizedDescriptionKey: "Delegate handling required"])
    }
}

extension WebAuthnManager: ASAuthorizationControllerDelegate {
    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        guard let credential = authorization.credential as? ASPublicKeyCredentialDescriptor else {
            return
        }
        // Handle successful credential creation
        print("Credential created: \(credential)")
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        print("Authorization error: \(error)")
    }
}
