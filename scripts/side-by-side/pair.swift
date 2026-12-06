import AppKit
// pair <mac.png> <ios.png> <out.png>: both scaled to one height, Mac on the left, on the app's background.
let a = CommandLine.arguments
func cg(_ p: String) -> CGImage {
    let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil)!
    return CGImageSourceCreateImageAtIndex(src, 0, nil)!
}
let mac = cg(a[1]), ios = cg(a[2])
let h = 1400.0, pad = 40.0, gap = 60.0
let mw = Double(mac.width) * h / Double(mac.height), iw = Double(ios.width) * h / Double(ios.height)
let W = Int(pad * 2 + mw + gap + iw), H = Int(h + pad * 2)
let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.setFillColor(CGColor(srgbRed: 0.05, green: 0.06, blue: 0.07, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
ctx.interpolationQuality = .high
ctx.draw(mac, in: CGRect(x: pad, y: pad, width: mw, height: h))
ctx.draw(ios, in: CGRect(x: pad + mw + gap, y: pad, width: iw, height: h))
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[3]))
print(a[3], W, "x", H)
