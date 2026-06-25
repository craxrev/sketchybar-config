import AppKit

// textfit: prints how many leading characters of a string fit within a pixel
// width for a given font/style/size. Used to align the media widget's two text
// rows so they clip/scroll at the same column edge despite SF Pro being a
// proportional font.
//
// usage: textfit <family> <style> <size> <maxWidthPx> <string>
// prints: the largest prefix length (in characters) whose rendered width <= max,
//         or the full length if the whole string fits.

let args = CommandLine.arguments
guard args.count >= 6 else { print("0"); exit(0) }

let family = args[1]
let style = args[2]
let size = CGFloat(Double(args[3]) ?? 11)
let maxW = CGFloat(Double(args[4]) ?? 100)
let str = args[5]

func makeFont(_ family: String, _ style: String, _ size: CGFloat) -> NSFont {
    let fm = NSFontManager.shared
    if let members = fm.availableMembers(ofFontFamily: family) {
        for m in members {
            if let ps = m[0] as? String, let st = m[1] as? String,
               st.caseInsensitiveCompare(style) == .orderedSame,
               let f = NSFont(name: ps, size: size) {
                return f
            }
        }
    }
    // Fall back to the system font (SF Pro) at the requested weight.
    let s = style.lowercased()
    let weight: NSFont.Weight = s.contains("black") ? .black
        : s.contains("heavy") ? .heavy
        : s.contains("semibold") ? .semibold
        : s.contains("bold") ? .bold
        : .regular
    return NSFont.systemFont(ofSize: size, weight: weight)
}

let attrs: [NSAttributedString.Key: Any] = [.font: makeFont(family, style, size)]

// sketchybar's max_chars counts Unicode codepoints (it counts UTF-8 lead bytes),
// so measure and count by unicode scalars to keep the clip on the intended column.
let scalars = Array(str.unicodeScalars)

if (str as NSString).size(withAttributes: attrs).width <= maxW {
    print(scalars.count)
    exit(0)
}

var count = 0
var prefix = String.UnicodeScalarView()
for sc in scalars {
    prefix.append(sc)
    if (String(prefix) as NSString).size(withAttributes: attrs).width <= maxW {
        count += 1
    } else {
        break
    }
}
print(count)
