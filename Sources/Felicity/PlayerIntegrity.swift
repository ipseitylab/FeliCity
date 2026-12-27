#if FELICITY_PLAYER
import Foundation
import Security
import CivicCore
import FelicityContracts

enum PlayerIntegrity {
    /// Verify the complete bundle before reading shaders, translations or the
    /// Blender adapter. User-installed data is validated separately.
    static func verify() throws {
        var game: SecStaticCode?
        var requirement: SecRequirement?
        let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures)
        let source=BuildOrigin.current
        guard source.valid,Bundle.main.bundleIdentifier==source.bundleID,
              Bundle.main.object(forInfoDictionaryKey:"FelicityChannel") as? String==source.channel.rawValue
        else{throw Violation("invalidSignature")}
        #if FELICITY_LOCAL_SITE
        // The ad hoc signing identifier carries local attribution. Verify the
        // bundle ID here and the complete signing identifier separately below.
        let rule = "info[CFBundleIdentifier] = \"\(source.bundleID)\""
        #else
        var rule = "identifier \"\(source.bundleID)\""
        #endif
        #if FELICITY_DISTRIBUTION
        let team = String(cString: fel_player_team())
        rule += " and anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists"
        rule += " and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"
        rule += " and certificate leaf[subject.OU] = \"\(team)\""
        #endif
        var signing: CFDictionary?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &game) == errSecSuccess,
              let game,
              SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
              let requirement,
              SecStaticCodeCheckValidity(game, flags, requirement) == errSecSuccess,
              SecCodeCopySigningInformation(game, SecCSFlags(rawValue: kSecCSSigningInformation), &signing) == errSecSuccess,
              let info = signing as? [String: Any],
              let bits = info[kSecCodeInfoFlags as String] as? UInt32,
              bits & SecCodeSignatureFlags.runtime.rawValue != 0 else { throw Violation("invalidSignature") }
        #if FELICITY_LOCAL_SITE
        guard source.channel == .local, bits & SecCodeSignatureFlags.adhoc.rawValue != 0,
              let identifier = info[kSecCodeInfoIdentifier as String] as? String,
              AssetPack.digest(Data(identifier.utf8)) == String(cString: fel_local_id_digest())
        else { throw Violation("invalidSignature") }
        #endif
        if let expected=source.team {
            guard let actual=info[kSecCodeInfoTeamIdentifier as String] as? String,actual==expected
            else{throw Violation("invalidSignature")}
        }
    }
}
#endif
