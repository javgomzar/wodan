package ass

import "core:log"


Unicode_Range_Name :: enum {
    Basic_Latin,
    Latin1_Supplement,
    Latin_Extended,
    IPA,
    Spacing_Modifier_Letters,
    Combining_Diacritical_Marks,
    Greek_Coptic,
    Cyrillic,
    Cyrillic_Supplement,
    Armenian,
    Hebrew,
    Arabic,
}

unicode_ranges := [Unicode_Range_Name][2]i32 {
    .Basic_Latin                 = {0x21, 0x7e},
    .Latin1_Supplement           = {0xa1, 0xff},
    .Latin_Extended              = {0x100, 0x24f},
    .IPA                         = {0x250, 0x2af},
    .Spacing_Modifier_Letters    = {0x2b0, 0x2ff},
    .Combining_Diacritical_Marks = {0x300, 0x36f},
    .Greek_Coptic                = {0x370, 0x3ff},
    .Cyrillic                    = {0x400, 0x4ff},
    .Cyrillic_Supplement         = {0x500, 0x52f},
    .Armenian                    = {0x530, 0x58f},
    .Hebrew                      = {0x590, 0x5ff},
    .Arabic                      = {0x600, 0x6ff},
}

Unicode_Range_Flags :: bit_set[Unicode_Range_Name]

Language :: enum {
    English,
    Spanish,
    French,
    Italian,
    German,
    Russian,
    Greek,
}

language_code :: [Language]string {
    .English = "EN",
    .Spanish = "ES",
    .French = "FR",
    .Italian = "IT",
    .German = "DE",
    .Russian = "RU",
    .Greek = "EL",
}

get_language :: proc(short: string) -> (language: Language) {
    switch short {
        case language_code[.English]:
            language = .English
        case language_code[.Spanish]:
            language = .Spanish
        case language_code[.French]:
            language = .French
        case language_code[.Italian]:
            language = .Italian
        case language_code[.German]:
            language = .German
        case language_code[.Russian]:
            language = .Russian
        case language_code[.Greek]:
            language = .Greek
        case:
            log.fatal("Invalid language")
    }
    return
}

unicode_range_flags := [Language]Unicode_Range_Flags {
    .English = {.Basic_Latin},
    .Spanish = {.Basic_Latin, .Latin1_Supplement},
    .French  = {.Basic_Latin, .Latin1_Supplement, .Latin_Extended},
    .Italian = {.Basic_Latin, .Latin1_Supplement},
    .German  = {.Basic_Latin, .Latin1_Supplement, .Latin_Extended},
    .Russian = {.Cyrillic},
    .Greek   = {.Greek_Coptic},
}

get_language_glyph_count :: proc(language: Language) -> (count: int) {
    for flag in unicode_range_flags[language] {
        range := unicode_ranges[flag]
        count += int(range[1] - range[0])
    }
    return
}

Text :: struct {
    content: [Language]string,
}
