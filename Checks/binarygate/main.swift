// How the app that ships takes its preview plug-in: Sources/PreviewLoader.swift compiled as build.sh compiles it (QC_APP_BUILD), in a
// program outside any app, with QC_PREVIEW_BUNDLE naming a made-up plug-in that has nothing wrong with it. Checks/binarygate.sh builds
// and runs it. That the checks' own build of the loader does go by QC_PREVIEW_BUNDLE is Checks/panel/plugin.swift's.
//   QC_PREVIEW_BUNDLE   the made-up plug-in, inside QC_SAMPLE_APP; it sets QC_PLANTED_LOADED as it is loaded
//   QC_BUILT_APP        build/cl_quick.app, when there is one

import Foundation

CheckHome.require()

var fails = 0
func check(_ what: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
    print(ok ? "PASS \(what)" : "FAIL \(what) \(detail())")
    if !ok { fails += 1 }
}
func value(_ name: String) -> String { getenv(name).map { String(cString: $0) } ?? "" }
var nothingLoaded: Bool { value("QC_PLANTED_LOADED").isEmpty && !QCPreviewLoader.isLoaded && NSClassFromString(QCPreviewLoader.principalClass) == nil }
func said() -> String { "\(String(describing: QCPreviewLoader.refused)), loaded: \(!nothingLoaded)" }

let told = URL(fileURLWithPath: value("QC_PREVIEW_BUNDLE"), isDirectory: true)
let sample = Bundle(path: value("QC_SAMPLE_APP")).map(QCPreviewLoader.App.init)

check("app build: the made-up plug-in QC_PREVIEW_BUNDLE names has nothing wrong with it",
      QCPreviewLoader.fault(told) == nil && Bundle(url: told).map { QCPreviewLoader.mismatch($0) == nil } == true, "\(String(describing: QCPreviewLoader.fault(told)))")
let place = QCPreviewLoader.place()?.path
check("app build: outside any app the place is still the program's own PlugIns, not the one QC_PREVIEW_BUNDLE names",
      place == Bundle.main.builtInPlugInsURL?.appendingPathComponent(QCPreviewLoader.bundleName).path && place != told.path, "\(String(describing: place))")
check("app build: …and nothing is loaded there", QCPreviewLoader.load() == nil && QCPreviewLoader.refused != nil && nothingLoaded, said())

// the same plug-in named outright: as this program's own it is refused, for it isn't inside it
QCPreviewLoader.find = { told }
check("app build: a plug-in outside the app is refused, wherever it comes from", QCPreviewLoader.load() == nil && nothingLoaded, said())
if let sample {
    QCPreviewLoader.app = { QCPreviewLoader.App(url:sample.url, program: sample.program, info: sample.info.merging(["CFBundleVersion": "2"]) { $1 }) }
    check("app build: inside an app of another build it is refused before it is loaded",
          QCPreviewLoader.load() == nil && QCPreviewLoader.refused?.contains("CFBundleVersion") == true && nothingLoaded, said())
    QCPreviewLoader.app = { sample }
    check("app build: inside the app it belongs to it is loaded", QCPreviewLoader.load() != nil && value("QC_PLANTED_LOADED") == "1", said())
} else { check("app build: the made-up app is there", false) }

if let built = Bundle(path: value("QC_BUILT_APP")), let plugIns = built.builtInPlugInsURL {
    let url = plugIns.appendingPathComponent(QCPreviewLoader.bundleName, isDirectory: true), app = QCPreviewLoader.App(built)
    var wrong = QCPreviewLoader.fault(url, app: app)
    if wrong == nil { if let bundle = Bundle(url: url) { wrong = QCPreviewLoader.mismatch(bundle, app: app) } else { wrong = "no bundle" } }
    check("app build: build/cl_quick.app would take the plug-in it has", wrong == nil, "\(String(describing: wrong))")
} else { print("note: no build/cl_quick.app to look at") }
exit(fails == 0 ? 0 : 1)
