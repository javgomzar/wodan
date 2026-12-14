package ass

import "core:os"
import "core:fmt"
import "core:mem"
import vmem "core:mem/virtual"
import "core:log"
import "core:time"
import "core:slice"
import "core:strings"
import "core:container/pool"
import stbi "vendor:stb/image"
import "../common"


ASSET_ID_LENGTH :: 32
ID :: distinct [ASSET_ID_LENGTH]byte

ass_id :: proc(str: string) -> (result: ID) {
    copy(result[:], str)
    return
}

str_id :: proc(id: ^ID) -> string {
    return strings.string_from_null_terminated_ptr(raw_data(id[:]), ASSET_ID_LENGTH)
}

Asset :: struct {
    id: ID,
    data: union {
        Material,
        Mesh,
        Texture,
        Skeleton,
        Animation,
        Font,
        Graphic,
    },
}

valid_formats := []string{
    "glb",
    "jpg",
    "jpeg",
    "png",
    "svg",
    "ttf"
}

File_Header :: struct {
    magic_number:     u32,
    necessary_memory: u64,
}

read_file_header :: proc(memory: []byte) -> (result: File_Header, ok: bool) {
    header := cast(^File_Header)raw_data(memory)
    ok = header.magic_number == 0xffaaaacc
    result = header^
    return
}

Asset_Pack :: struct {
    assets: []Asset,
    memory: []byte `serialize:"false"`,
}

// This struct contains all asset packs. It can only contain members of type Asset_Pack
Catalog :: struct {
    animation: Asset_Pack,
    system:    Asset_Pack,
}

Manager :: struct {
    language: Language,
    catalog: Catalog,
    registry: map[ID]^Asset,
    fonts: [dynamic]^Font,
    textures: [dynamic]^Texture,
    meshes: [dynamic]^Mesh,
}

add_asset_pack :: proc(manager: ^Manager, path: string, force_process: bool = false) -> Asset_Pack {
    _, pack_name := os.split_path(path)
    
    process := force_process
    files := make([dynamic]struct {path: string, modification_time: time.Time})
    defer {
        for file in files {
            delete(file.path)
        }
        delete(files)
    }
    
    entries, err := os.read_all_directory_by_path(path, context.temp_allocator)
    if err != nil {
        log.error("Failed to load contents of directory ", path, ".", sep="")
        return {}
    }
    for entry in entries {
        if entry.type == .Regular {
            filename, extension := os.split_filename(entry.name)
            if slice.contains(valid_formats, extension) {
                append(&files, {strings.clone(entry.fullpath), entry.modification_time})
            }
        }
    }

    asset_file_path := fmt.tprintf("%s/%s.ass", path, pack_name)
    if os.exists(asset_file_path) {
        file_info, error := os.stat(asset_file_path, context.temp_allocator)
        
        for import_file in files {
            if time.diff(file_info.modification_time, import_file.modification_time) > 0 {
                process = true
                break
            }
        }
    }
    else {
        process = true
    }

    result: Asset_Pack
    if process {
        arena: vmem.Arena
        error := vmem.arena_init_growing(&arena)
        if error != nil {
            log.fatal("Failed to initialize growing arena for asset serialization.")
        }
        allocator := vmem.arena_allocator(&arena)
        defer vmem.arena_destroy(&arena)

        assets := make([dynamic]Asset, context.allocator)
        defer delete(assets)
        for source_file in files {
            dir, filename := os.split_path(source_file.path)
            name, ext := os.split_filename(filename)
            switch ext {
                case "glb":
                    import_glb_asset(&assets, source_file.path, allocator)
                case "jpeg", "png":
                    texture := add_asset(&assets, name, Texture)
                    cstr := strings.clone_to_cstring(source_file.path, context.temp_allocator)
                    pixels := stbi.load(cstr, &texture.width, &texture.height, &texture.channels, 0)
                    texture.pixels = make([]byte, texture.width * texture.height * texture.channels, allocator)
                    copy(texture.pixels, pixels[:len(texture.pixels)])
                    stbi.image_free(pixels)
                case "svg":
                    graphic := add_asset(&assets, name, Graphic)

                case "ttf":
                    font := add_asset(&assets, name, Font)
                    font^ = import_ttf(source_file.path, .English, allocator)
                case "wav":
                    log.error("Asset file importing with extension '.", ext, "' hasn't been implemented yet.", sep="")
                case:
                    log.fatal("Invalid format '.", ext, "' for asset file.", sep = "")
            }
        }
        result.assets = assets[:]
        necessary_memory: int = 0
        add_necessary_memory_size(&necessary_memory, result)
        start := common.get_wall_clock()
        write(&result, asset_file_path, necessary_memory)
        end := common.get_wall_clock()
        log.info(asset_file_path, "written in", common.get_seconds_elapsed(start, end), "seconds.")
    }
    start := common.get_wall_clock()
    load(&result, asset_file_path)
    end := common.get_wall_clock()

    for &asset in result.assets {
        manager.registry[asset.id] = &asset
        #partial switch &variant in asset.data {
            case Font:
                font := &variant
                append(&manager.fonts, font)
                for &glyph, index in variant.glyphs {
                    font.code_to_index[glyph.code] = i32(index)
                    font.glyph_id_to_index[glyph.id] = i32(index)
                }
            case Texture:
                append(&manager.textures, &variant)
            case Mesh:
                append(&manager.meshes, &variant)
        }
    }

    log.info(asset_file_path, "loaded in", common.get_seconds_elapsed(start, end), "seconds.")
    free_all(context.temp_allocator)
    return result
}

add_asset :: proc(assets: ^[dynamic]Asset, name: string, $T: typeid) -> ^T {
    append(assets, Asset{
        id = ass_id(name),
        data = T{},
    })
    return (&assets[len(assets)-1].data.(T)) or_else nil
}

get_asset :: proc(manager: ^Manager, id: ID, $T: typeid) -> ^T { 
    if asset, id_ok := manager.registry[id]; id_ok {
        if type, type_ok := asset.data.(T); type_ok {
            return &asset.data.(T)
        }
        log_id := id
        log.error("Asset '", str_id(&log_id), "' is not of type ", typeid_of(T))
    }
    else {
        if id != {} {
            log_id := id
            log.error("No asset found with ID '", str_id(&log_id), "'.", sep="")
        }
    }
    return nil
}

write :: proc(pack: ^Asset_Pack, path: string, necessary_memory: int) {    
    total_size := size_of(File_Header) + get_serialized_size(pack^)
    if len(pack.assets) > 0 {
        memory, error := make([]byte, total_size, context.allocator)
        if error != nil do log.fatal("Failed to allocate memory for asset processing")
        defer delete(memory)
    
        block := memory
        dump_to_memory(block, File_Header{
            magic_number = 0xffaaaacc,
            necessary_memory = u64(necessary_memory),
        })
        block = block[size_of(File_Header):]
    
        serialize(block, pack^)
    
        write_error := os.write_entire_file(path, memory)
        if write_error != nil do log.fatal("Failed to write asset file", path)
    }
    else do log.error("Skipping writing for empty asset pack ", path, ".", sep="")
}

load :: proc(pack: ^Asset_Pack, path: string) {
    data, error := os.read_entire_file(path, context.allocator)
    defer delete(data)
    if error != nil {
        log.error("Failed to read asset file ", path, ".", sep="")
        return
    }

    header, ok := read_file_header(data)
    if !ok {
        log.error("Asset pack file at", path, "is corrupt. Skipping load.")
        return
    }
    block := data[size_of(File_Header):]

    memory := make_aligned([]byte, header.necessary_memory, 64, context.allocator)
    arena: mem.Arena
    mem.arena_init(&arena, memory)

    deserialize(block, pack^, &arena)
    assert(u64(arena.offset) == header.necessary_memory)
}

initialize_manager :: proc(manager: ^Manager) {
    manager.language = .English
    manager.catalog.system = add_asset_pack(manager, "file/asset/system", force_process = true)
}
