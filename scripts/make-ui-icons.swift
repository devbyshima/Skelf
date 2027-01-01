#!/usr/bin/env swift
// Turns Keyline's SVGs (scripts/keyline-icons) into the vector PDFs the app shows as its icons
// (Sources/Skelf/Resources/Icons). PDFs, as macOS draws those as templates everywhere; see
// make-menubar-pdf.swift for what went wrong with an SVG.
//
// Usage:  swift scripts/make-ui-icons.swift
// Run from the repo root after adding an SVG, then give the icon a case in Sources/Skelf/Icon.swift.

import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let source = root.appendingPathComponent("scripts/keyline-icons")
let target = root.appendingPathComponent("Sources/Skelf/Resources/Icons")
let files = FileManager.default
try? files.removeItem(at: target)
try files.createDirectory(at: target, withIntermediateDirectories: true)

let drawings = try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)
    .filter { $0.pathExtension == "svg" }
for file in drawings {
    guard let svg = NSImage(contentsOf: file) else { fatalError("cannot read \(file.lastPathComponent)") }
    var page = CGRect(x: 0, y: 0, width: 24, height: 24)
    let name = file.deletingPathExtension().lastPathComponent
    guard let pdf = CGContext(target.appendingPathComponent(name + ".pdf") as CFURL, mediaBox: &page, nil) else {
        fatalError("cannot write \(name).pdf")
    }
    pdf.beginPDFPage(nil)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: pdf, flipped: false)
    svg.draw(in: page, from: .zero, operation: .sourceOver, fraction: 1)
    pdf.endPDFPage()
    pdf.closePDF()
}
try files.copyItem(at: source.appendingPathComponent("LICENSE"), to: target.appendingPathComponent("LICENSE"))
print("\(drawings.count) icons in \(target.path)")
