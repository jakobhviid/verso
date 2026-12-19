import Foundation

// Immich v5 answers `null` for the strings v4 answers empty: a person's or user's name, a session's device.
@main struct NullStringChecks {
    static func main() throws {
        func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
            try JSONDecoder().decode(type, from: Data(json.utf8))
        }
        let person = try decode(Person.self, #"{"id":"p1","name":null,"isHidden":false}"#)
        precondition(person.name.isEmpty)
        let named = try decode(Person.self, #"{"id":"p1","name":"Ada","isHidden":false}"#)
        precondition(named.name == "Ada")
        let unnamed = try decode(Person.self, #"{"id":"p1","isHidden":false}"#)
        precondition(unnamed.name.isEmpty, "a missing name reads as empty")
        let face = try decode(AssetPerson.self, #"{"id":"p1","name":null}"#)
        precondition(face.name.isEmpty)
        let user = try decode(User.self, #"{"id":"u1","email":"a@example.invalid","name":null,"profileImagePath":null}"#)
        precondition(user.name.isEmpty && user.profileImagePath == nil)
        let login = try decode(LoginResponse.self, #"{"accessToken":"t","userId":"u1","userEmail":"a@example.invalid","name":null}"#)
        precondition(login.name.isEmpty)
        let admin = try decode(AdminUser.self, #"{"id":"u1","name":null,"email":"a@example.invalid","isAdmin":false}"#)
        precondition(admin.name.isEmpty)
        let partner = try decode(SharingPartner.self, #"{"id":"u1","name":null,"email":"a@example.invalid"}"#)
        precondition(partner.name.isEmpty)
        let device = try decode(AccountDevice.self, #"{"id":"s1","current":true,"deviceOS":null,"deviceType":null,"updatedAt":"2026-01-01"}"#)
        precondition(device.deviceOS.isEmpty && device.deviceType.isEmpty)
        precondition(Person(id: "p2", name: "Grace", isHidden: false, isFavorite: nil, birthDate: nil).name == "Grace")
        do {
            _ = try decode(Person.self, #"{"id":"p1","name":7,"isHidden":false}"#)
            preconditionFailure("a name that is not a string is still refused")
        } catch is DecodingError {}
        print("Null string checks passed: names and devices read null and missing as empty.")
    }
}
