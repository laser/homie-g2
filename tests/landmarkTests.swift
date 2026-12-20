import Foundation
import CoreLocation

@main struct LandmarkTests {
    static func main() throws {
        let q = LandmarkQuery(bearing: 90, meters: 4828, kind: "building")
        let origin = CLLocation(latitude: 51.5, longitude: -0.2)
        let target = q.target(from: origin)
        precondition(abs(target.distance(from: origin) - 4828) < 25 && target.coordinate.longitude > -0.14)
        let across = q.target(from: CLLocation(latitude: 0, longitude: 179.99))
        precondition(across.coordinate.longitude < -179)
        let candidates = q.candidates(from: origin, places: [("West", origin), ("East", target)])!
        precondition(candidates.contains("East") && !candidates.contains("West") && !candidates.contains("51.5"))
        func fix(_ accuracy: Double, _ age: Double) -> CLLocation {
            CLLocation(coordinate: origin.coordinate, altitude: 0, horizontalAccuracy: accuracy,
                       verticalAccuracy: 0, timestamp: Date(timeIntervalSinceNow: -age))
        }
        precondition(q.usable(fix(15, 2)) && !q.usable(fix(1000, 2)) && !q.usable(fix(15, 200)))
        precondition(LandmarkQuery.decode(#"{"bearing":90,"meters":-1,"kind":"building"}"#) == nil)
        let nearbyFix = MapQuery.location("")
        let samples = [fix(5, 60), fix(500, 0), fix(25, 0)]
        precondition(samples.first(where: nearbyFix.usable)?.horizontalAccuracy == 25)
        precondition(!MapQuery.landmark(.init(bearing: 90, meters: 50, kind: "tower")).usable(samples[2]))
        let call = #"{"type":"function_call","name":"find_landmarks","call_id":"c1","arguments":"{\"bearing\":90,\"meters\":4828,\"kind\":\"building\"}"}"#
        let response = Data("{\"output\":[\(call)]}".utf8)
        let decoded = try OpenAIClient.lookupQuery(response)
        guard case .landmark(let landmark) = decoded else { fatalError() }
        precondition(landmark.meters == q.meters)
        let nearby = Data(#"{"output":[{"type":"function_call","name":"current_location","call_id":"near","arguments":"{\"search\":\"doner kebab\"}"}]}"#.utf8)
        guard case .location(let search) = try OpenAIClient.lookupQuery(nearby) else { fatalError() }
        precondition(search == "doner kebab")
        let local = try MapQuery.location(search).result(fix: fix(15, 2), city: "Test City",
            places: [("Kebab", target, "Lincoln Ave"), ("Too far", across, "Lincoln St")])
        precondition(local.contains("Lincoln Ave") && local.contains("Test City") && !local.contains("Too far"))
        precondition(local.contains("51.5") && local.contains("-0.2"))
        let disabled = try OpenAIClient.makeRequest(audio: Data([1]), history: [], key: "dummy")
        precondition(!String(decoding: disabled.httpBody!, as: UTF8.self).contains("current_location"))
        let injected = Data("{\"output\":[{\"type\":\"web_search_call\"},\(call)]}".utf8)
        do { _ = try OpenAIClient.lookupQuery(injected); fatalError() } catch is LookupFailure {}
        for mode in InferenceSettings.Web.allCases {
            let request = try OpenAIClient.makeRequest(audio: Data([1]), history: [], key: "test",
                                                      settings: .init(web: mode), locationEnabled: true)
            let original = String(decoding: request.httpBody!, as: UTF8.self)
            precondition(original.contains("current_location") && !original.contains("51.5"))
            let second = try OpenAIClient.followUp(request, response: nearby, result: local)
            let roundTrip = try JSONSerialization.jsonObject(with: second.httpBody!) as! [String: Any]
            let last = (roundTrip["input"] as! [[String: Any]]).last!
            precondition(last["call_id"] as? String == "near" && last["output"] as? String == local)
            let next = try OpenAIClient.followUp(request, response: response, result: candidates)
            let json = try JSONSerialization.jsonObject(with: next.httpBody!) as! [String: Any]
            let input = json["input"] as! [[String: Any]]
            precondition(input.last?["call_id"] as? String == "c1" && input.last?["output"] as? String == candidates)
            precondition((json["tools"] as! [[String: Any]]).count == (mode == .off ? 0 : 1))
            precondition(json["store"] as? Bool == false)
        }
        print("Projection, filtering, location quality, and tool round trips passed")
    }
}
