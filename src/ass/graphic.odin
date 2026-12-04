package ass

import "core:os"
import "core:log"
import "core:encoding/xml"

Graphic :: struct {
    
}

load_graphic :: proc(path: string) {
    document, error := xml.load_from_file(path)
    if error != nil {
        log.error("Failed to parse SVG file", path)
        return
    }

    for element in document.elements {
        
    }
}
