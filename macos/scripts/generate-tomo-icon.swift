#!/usr/bin/env swift
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-tomo-icon.swift <output-AppIcon.icon-path>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let assetsDir = outDir.appendingPathComponent("Assets", isDirectory: true)
let fm = FileManager.default
try? fm.removeItem(at: outDir)
try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)

func evalQuad(_ p0: (Double, Double), _ p1: (Double, Double), _ p2: (Double, Double), _ t: Double)
    -> ((Double, Double), (Double, Double)) {
    let u = 1.0 - t
    let x = u * u * p0.0 + 2 * u * t * p1.0 + t * t * p2.0
    let y = u * u * p0.1 + 2 * u * t * p1.1 + t * t * p2.1
    let dx = 2 * u * (p1.0 - p0.0) + 2 * t * (p2.0 - p1.0)
    let dy = 2 * u * (p1.1 - p0.1) + 2 * t * (p2.1 - p1.1)
    let len = max(hypot(dx, dy), 1e-6)
    return ((x, y), (-dy / len, dx / len))
}

func ribbonPath(_ p0: (Double, Double), _ p1: (Double, Double), _ p2: (Double, Double), radius: Double, steps: Int = 32) -> String {
    var top: [(Double, Double)] = []
    var bot: [(Double, Double)] = []
    for i in 0...steps {
        let t = Double(i) / Double(steps)
        let ((x, y), (nx, ny)) = evalQuad(p0, p1, p2, t)
        top.append((x + nx * radius, y + ny * radius))
        bot.append((x - nx * radius, y - ny * radius))
    }
    var parts = [String(format: "M %.2f %.2f", top[0].0, top[0].1)]
    for pt in top.dropFirst() {
        parts.append(String(format: "L %.2f %.2f", pt.0, pt.1))
    }
    parts.append(String(format: "A %.2f %.2f 0 0 0 %.2f %.2f", radius, radius, bot.last!.0, bot.last!.1))
    for pt in bot.dropLast().reversed() {
        parts.append(String(format: "L %.2f %.2f", pt.0, pt.1))
    }
    parts.append(String(format: "A %.2f %.2f 0 0 0 %.2f %.2f Z", radius, radius, top[0].0, top[0].1))
    return parts.joined(separator: " ")
}

let leftEye = ribbonPath((374, 486), (409, 432), (444, 486), radius: 13.0)
let rightEye = ribbonPath((580, 486), (615, 432), (650, 486), radius: 13.0)
let smile = ribbonPath((454, 552), (512, 604), (570, 552), radius: 12.0)

let faceSVG = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <path fill="#A5ECFF" d="\(leftEye)"/>
  <path fill="#A5ECFF" d="\(rightEye)"/>
  <path fill="#A5ECFF" d="\(smile)"/>
</svg>
"""

let shellSVG = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
  <defs>
    <linearGradient id="shell" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#F1F5F9"/>
      <stop offset="65%" stop-color="#CBD5E1"/>
      <stop offset="100%" stop-color="#94A3F8"/>
    </linearGradient>
    <linearGradient id="screen" x1="0" y1="0" x2="0" y2="1">
      <stop offset="0%" stop-color="#080B14"/>
      <stop offset="100%" stop-color="#12182C"/>
    </linearGradient>
  </defs>
  <rect x="190" y="446" width="42" height="112" rx="21" fill="#6C7BFF"/>
  <rect x="792" y="446" width="42" height="112" rx="21" fill="#6C7BFF"/>
  <rect x="218" y="244" width="588" height="536" rx="148" fill="url(#shell)"/>
  <circle cx="512" cy="298" r="16" fill="#FFE29A"/>
  <rect x="278" y="338" width="468" height="324" rx="100" fill="#7DD3FC" opacity="0.45"/>
  <rect x="282" y="342" width="460" height="316" rx="96" fill="url(#screen)"/>
  <circle cx="468" cy="712" r="10" fill="#6C7BFF" opacity="0.55"/>
  <circle cx="512" cy="712" r="10" fill="#6C7BFF" opacity="0.55"/>
  <circle cx="556" cy="712" r="10" fill="#6C7BFF" opacity="0.55"/>
</svg>
"""

let iconJSON = """
{
  "fill" : {
    "linear-gradient" : [
      "display-p3:0.05098,0.06667,0.11765,1.00000",
      "display-p3:0.10196,0.13333,0.22745,1.00000"
    ],
    "orientation" : {
      "start" : { "x" : 0.5, "y" : 0 },
      "stop" : { "x" : 0.5, "y" : 1 }
    }
  },
  "groups" : [
    {
      "layers" : [
        {
          "blend-mode" : "normal",
          "glass" : true,
          "image-name" : "tomo-face.svg",
          "name" : "tomo-face",
          "position" : { "scale" : 1.08, "translation-in-points" : [ 0, 0 ] }
        },
        {
          "blend-mode" : "normal",
          "glass" : true,
          "image-name" : "tomo-shell.svg",
          "name" : "tomo-shell",
          "position" : { "scale" : 1.08, "translation-in-points" : [ 0, 0 ] }
        }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.5 },
      "translucency" : { "enabled" : true, "value" : 0.5 }
    }
  ],
  "supported-platforms" : {
    "circles" : [ "watchOS" ],
    "squares" : "shared"
  }
}
"""

try faceSVG.write(to: assetsDir.appendingPathComponent("tomo-face.svg"), atomically: true, encoding: .utf8)
try shellSVG.write(to: assetsDir.appendingPathComponent("tomo-shell.svg"), atomically: true, encoding: .utf8)
try iconJSON.write(to: outDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
