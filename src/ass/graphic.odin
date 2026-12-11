package ass

import "core:os"
import "core:log"
import "core:encoding/xml"

Graphic :: struct {
    content: []Graphic_Content,
}

Graphic_Path :: struct {
    style: struct {
        fill: [4]f32,
        fill_opacity: f32,
        stroke_width: f32,
    },
}

Graphic_Content :: union {
    Graphic_Path
}

load_graphic :: proc(path: string) -> (result: Graphic) {
    document, error := xml.load_from_file(path)
    if error != nil {
        log.error("Failed to parse SVG file", path, "as XML.")
        return
    }

    for element in document.elements {
        if element.ident == "g" {
            for child in element.value {
                switch variant in child {
                    case string:

                    case xml.Element_ID:
                        content := document.elements[variant]
                        switch content.ident {
                            case "path":
                                for attrib in content.attribs {

                                }
                        }
                        
                }
            }
        }
    }

    return
}
