import Foundation

@main struct DirectTests {
    static func main() throws {
        let req = try OpenAIClient.makeRequest(audio: Data([0,1]), history: (0...4).map { Turn(question: "q", answer: String($0)) }, key: "dummy")
        precondition(req.url?.absoluteString == "https://api.openai.com/v1/responses")
        precondition(req.value(forHTTPHeaderField: "Authorization") == "Bearer dummy")
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        precondition(body["store"] as? Bool == false)
        let input = body["input"] as! [[String: Any]]
        precondition(input.count == 9 && input.first?["role"] as? String == "user" && input[1]["content"] as? String == "1")
        let part = (input.last!["content"] as! [[String: Any]])[0]
        precondition(part["audio_url"] as? String == "data:audio/pcm;base64,AAE=")
        let data = Data(#"{"output":[{"type":"reasoning"},{"content":[{"type":"output_text","text":"It  works"}]}]}"#.utf8)
        precondition(OpenAIClient.parse(data, status: 200).0?.turn.answer == "It works")
        for code in [401,403,429,500] {
            precondition(OpenAIClient.parse(data, status: code).0 == nil)
        }
        precondition(OpenAIClient.parse(nil, status: 200).1 != nil)
        let reply = Data(#"{"output":[{"content":[{"type":"output_text","text":"France | Capital?\nParis."}]}]}"#.utf8)
        let result = OpenAIClient.parse(reply, status: 200).0!
        precondition(result.title == "France" && result.turn.question == "Capital?" && result.turn.answer == "Paris.")
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        precondition(InferenceSettings.load(from: defaults) == InferenceSettings())
        defaults.set(Data(#"{"model":"gpt-audio-1.5","effort":"high"}"#.utf8), forKey: AppStorageKeys.inference)
        let migrated = InferenceSettings.load(from: defaults)
        precondition(migrated.effort == .high && migrated.webMode == .auto)
        for mode in InferenceSettings.Web.allCases {
            for effort in InferenceSettings.Effort.allCases {
                let settings = InferenceSettings(web: mode, effort: effort)
                settings.save(to: defaults)
                precondition(InferenceSettings.load(from: defaults) == settings)
                let req = try OpenAIClient.makeRequest(audio: Data([1,2]), history: [], key: "dummy", settings: settings)
                let obj = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
                precondition(obj["model"] as? String == "gpt-6.3-astra" && obj["store"] as? Bool == false)
                precondition(req.url?.path == "/v1/responses")
                precondition((obj["reasoning"] as? [String:String])?["effort"] == effort.rawValue)
                if mode == .off {
                    precondition(obj["tools"] == nil && obj["stream"] == nil && obj["tool_choice"] == nil)
                } else {
                    precondition((obj["tools"] as? [[String:String]])?.first?["type"] == "web_search")
                    precondition(obj["tool_choice"] as? String == (mode == .always ? "required" : "auto"))
                    precondition(obj["stream"] as? Bool == true)
                }
            }
        }
        guard case .searching = OpenAIClient.event(#"data: {"type":"response.web_search_call.searching"}"#) else { fatalError() }
        let line = #"data: {"type":"response.completed","response":{"output":[{"type":"web_search_call"},{"content":[{"type":"output_text","text":"FT | News?\nNews ([FT](https://ft.com))","annotations":[{"type":"url_citation","title":"FT","url":"https://ft.com","start_index":16,"end_index":38},{"type":"url_citation","url":"javascript:alert(1)"}]}]}]}}"#
        guard case .result(let data) = OpenAIClient.event(line) else { fatalError() }
        let turn = OpenAIClient.parse(data, status: 200).0!.turn
        precondition(turn.sources?.count == 1 && turn.sources?.first?.url.host == "ft.com")
        precondition(turn.answer == "News [1]")
        print("Web modes, streaming, citations, migration and audio request tests passed")
    }
}
