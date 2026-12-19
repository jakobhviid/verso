// Offline checks for how Immich's error bodies read: a validation failure names each field.
import Foundation

@main struct ServerErrorChecks {
    static func main() throws {
        func text(_ json: String) throws -> String? {
            try JSONDecoder().decode(ImmichClient.ServerErrorBody.self, from: Data(json.utf8)).text
        }
        let validation = try text(#"""
            {"message":"Validation failed","errors":[
            {"code":"too_big","path":["size"],"message":"Too big: expected number to be <=1000","maximum":1000},
            {"code":"invalid_type","path":["assetIds",0],"message":"Invalid UUID"},
            {"code":"custom","path":[],"message":"Choose one"}]}
            """#)
        precondition(validation == "size: Too big: expected number to be <=1000\nassetIds.0: Invalid UUID\nChoose one", validation ?? "nil")
        let plain = try text(#"{"message":"Not found or no asset.read access"}"#)
        precondition(plain == "Not found or no asset.read access")
        let many = try text(#"{"message":["a","b"]}"#)
        precondition(many == "a\nb")
        let empty = try text(#"{"message":"Validation failed","errors":[]}"#)
        precondition(empty == "Validation failed")
        print("Server error checks passed: each field of a validation failure, plain and listed messages.")
    }
}
