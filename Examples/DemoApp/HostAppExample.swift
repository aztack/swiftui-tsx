// Example host integration snippet for a macOS SwiftUI app
import SwiftUI
import SwiftUITSX
import SwiftUITSXCore
import SwiftUITSXPalette
import SwiftUITSXRuntime

@MainActor
final class DemoTSXHost {
    let runtime = TSXRuntime(defaultTitle: "DemoApp")
    let paletteService = TSXPaletteUIService()

    init() {
        TSXPaletteKit.registerComponents()

        runtime.registerAsyncFunction(
            "pingRepo",
            doc: TSXHostFunctionDoc(
                name: "pingRepo",
                paramsType: "{ name: string }",
                returnType: "{ message: string }",
                description: "Returns a greeting for the chosen repository"
            )
        ) { params in
            let name = params["name"]?.stringValue ?? "unknown"
            return .object(["message": .string("Pinged \(name) from Swift!")])
        }
    }

    func makeEmbeddedCanvasView(tsxFileURL: URL) -> some View {
        TSXView(fileURL: tsxFileURL, runtime: runtime)
    }

    func openPalette(tsxFileURL: URL) async throws -> JSONValue {
        let code = try String(contentsOf: tsxFileURL, encoding: .utf8)
        return try await paletteService.present(
            source: code,
            filename: tsxFileURL.path,
            fileURL: tsxFileURL,
            runtime: runtime
        )
    }
}
