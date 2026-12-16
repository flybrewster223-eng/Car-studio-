import UIKit

/// Saves the demo as one web page that opens in any browser.
enum WebExport {
    static func make(files: CarFiles, name: String) -> URL? {
        var pictures: [String: String] = [:]
        for shot in Shot.all where files.hasFinal(shot.id) {
            autoreleasepool {
                if let image = ImageFile.load(files.final(shot.id), maxPixel: 1920),
                   let data = image.jpegData(compressionQuality: 0.8) {
                    pictures[shot.id] = "data:image/jpeg;base64," + data.base64EncodedString()
                }
            }
        }
        var bases: [String: String] = [:]
        for shot in Shot.all { if let base = shot.base { bases[shot.id] = base } }
        guard let p = try? JSONEncoder().encode(pictures), let b = try? JSONEncoder().encode(bases),
              let picJSON = String(data: p, encoding: .utf8), let baseJSON = String(data: b, encoding: .utf8) else { return nil }
        let safe = name.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
        let page = template
            .replacingOccurrences(of: "%%NAME%%", with: safe)
            .replacingOccurrences(of: "%%BASES%%", with: baseJSON)
            .replacingOccurrences(of: "%%PICS%%", with: picJSON)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " -"))
        let clean = String(name.unicodeScalars.filter { allowed.contains($0) })
        let url = FileManager.default.temporaryDirectory.appending(path: "\(clean.isEmpty ? "Car" : clean) demo.html")
        do { try page.write(to: url, atomically: true, encoding: .utf8); return url } catch { return nil }
    }

    private static let template = #"""
    <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>%%NAME%%</title>
    <meta name="viewport" content="width=device-width,initial-scale=1"><style>
    *{box-sizing:border-box}html,body{height:100%}body{margin:0;background:#111;color:#fff;font:500 16px system-ui,sans-serif;display:flex;flex-direction:column;justify-content:center}
    h1{font-size:28px;margin:16px 20px}#v{position:relative;aspect-ratio:16/9;width:100%;max-width:calc((100vh - 170px)*1.778);margin:0 auto;touch-action:pan-y;user-select:none;-webkit-user-select:none;cursor:grab}
    #v img{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;pointer-events:none}#t{opacity:0;transition:opacity .45s}
    #b{display:flex;flex-wrap:wrap;gap:8px;justify-content:center;padding:16px}button{font:inherit;min-height:46px;padding:0 18px;border-radius:8px;border:1px solid #fff5;background:#222;color:#fff}button.on{background:#fff;color:#111}
    </style></head><body><h1>%%NAME%%</h1><div id="v"><img id="a" alt="%%NAME%%"><img id="t" alt=""></div><div id="b"></div>
    <script type="application/json" id="p">%%PICS%%</script><script>{
    const P=JSON.parse(document.getElementById('p').textContent),B=%%BASES%%,S=Object.keys(P).filter(k=>k.startsWith('spin')).sort();
    const N={doors:'Doors',trunk:'Trunk',hood:'Hood',lights:'Lights',dash:'Dashboard',front:'Front seats',rear:'Back seats',cargo:'Cargo'};
    const a=document.getElementById('a'),t=document.getElementById('t'),v=document.getElementById('v'),b=document.getElementById('b');
    let i=Math.max(0,S.indexOf('spin01')),on='',x=null,i0=0;
    const base=()=>{if(S[i])a.src=P[S[i]]},mark=()=>b.querySelectorAll('button').forEach(e=>e.className=e.dataset.k===on?'on':'');
    const open=async k=>{t.style.opacity=0;if(on===k){on='';return mark()}on=k;mark();const g=S.indexOf(B[k]);
      if(g>=0){let d=((g-i)%S.length+S.length)%S.length;if(d>S.length/2)d-=S.length;while(d){const s=Math.sign(d);i=(i+s+S.length)%S.length;d-=s;base();await new Promise(r=>setTimeout(r,90))}}
      if(on===k){t.src=P[k];t.style.opacity=1}};
    b.innerHTML=Object.keys(N).filter(k=>P[k]).map(k=>`<button data-k="${k}">${N[k]}</button>`).join('');
    b.onclick=e=>{const k=e.target.dataset.k;if(k)open(k)};
    v.onpointerdown=e=>{x=e.clientX;i0=i;v.setPointerCapture(e.pointerId)};
    v.onpointermove=e=>{if(x===null||!S.length)return;const n=((i0+Math.round((e.clientX-x)/(v.clientWidth/(S.length+2))))%S.length+S.length)%S.length;if(n!==i){i=n;on='';t.style.opacity=0;mark();base()}};
    v.onpointerup=v.onpointercancel=()=>x=null;base();
    }</script></body></html>
    """#
}
