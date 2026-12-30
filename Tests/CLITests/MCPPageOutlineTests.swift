import Foundation
import Testing

// `tools/list` and `ALOHAJET_PAGE_OUTLINE`: page outlines are on unless it says 0, false, off or
// no, and with them the two snapshot tools follow the nine, as read-only tools. With the variable
// unset, as the suite runs, see `MCPProtocolTests.toolsListIsThePageToolsWithSchemasAndAnnotations`.

@Suite("MCP tools/list and the page outline switch", .serialized)
struct MCPPageOutlineTests {

    private func listedTools(_ environment: [String: String]) async throws -> [[String: Any]] {
        let run = try await runCLI(
            ["--cdp", "1", "mcp"], stdin: #"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"# + "\n",
            environment: environment, timeout: 90)
        for line in run.stdout.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let data = line.data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  object["id"] as? Int == 2,
                  let tools = (object["result"] as? [String: Any])?["tools"] as? [[String: Any]]
            else { continue }
            return tools
        }
        Issue.record("no tools/list response: \(run.stdout)")
        return []
    }

    @Test func theSnapshotToolsFollowTheNineAsReadOnlyTools() async throws {
        let tools = try await listedTools(["ALOHAJET_PAGE_OUTLINE": "1"])
        let names = tools.compactMap { $0["name"] as? String }
        #expect(names == [
            "manage_tabs", "page_click", "page_type", "page_select", "get_text",
            "page_navigate", "page_press_keys", "page_wait_for", "page_upload",
            "page_grep", "page_read",
        ])
        for tool in tools where ["page_grep", "page_read"].contains(tool["name"] as? String) {
            let annotations = try #require(tool["annotations"] as? [String: Any])
            #expect(annotations["readOnlyHint"] as? Bool == true)
            #expect(annotations["destructiveHint"] as? Bool == false)
            let schema = try #require(tool["inputSchema"] as? [String: Any])
            #expect(schema["type"] as? String == "object")
        }
    }

    @Test func zeroFalseOffOrNoLeavesTheNine() async throws {
        for value in ["0", "false", "OFF", "no"] {
            let tools = try await listedTools(["ALOHAJET_PAGE_OUTLINE": value])
            #expect(tools.count == 9, "\(value)")
            #expect(!tools.contains { ($0["name"] as? String) == "page_grep" }, "\(value)")
        }
    }

    @Test func anyOtherValueKeepsThem() async throws {
        for value in ["", "yes"] {
            let names = try await listedTools(["ALOHAJET_PAGE_OUTLINE": value]).compactMap { $0["name"] as? String }
            #expect(names.suffix(2) == ["page_grep", "page_read"], "\(value)")
            #expect(names.count == 11, "\(value)")
        }
    }
}
