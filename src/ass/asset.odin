package ass

import "core:os"
import "core:log"
import "core:time"
import "core:slice"
import "core:container/pool"
import stbi "vendor:stb/image"


ID :: distinct u32

Metadata :: struct {
    source_path: string,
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
    link: ^Asset,
}

File_Header :: struct {
    magic_number: u32,
    asset_count:  u32,
}

read_file_header :: proc(memory: []byte) -> (result: File_Header, ok: bool) {
    header := cast(^File_Header)raw_data(memory)
    ok = header.magic_number == 0xffaaaacc
    result = header^
    return
}

Asset_Pack :: struct {
    path:         string,
    assets:       []ID,
}

Catalog :: struct {
    system:    Asset_Pack,
    male:      Asset_Pack,
    female:    Asset_Pack,
    animation: Asset_Pack,
}

Manager :: struct {
    next_id:  ID,
    language: Language,
    catalog:  Catalog,
    pool:     pool.Pool(Asset),
    registry: map[string]ID,
    assets:   map[ID]^Asset,
}

create_id :: proc(manager: ^Manager) -> ID {
    defer manager.next_id += 1
    return manager.next_id
}

add_asset :: proc(manager: ^Manager) -> ^Asset {
    asset, error := pool.get(&manager.pool)
    if error != nil do log.fatal("Failed to allocate new asset.")
    asset.id = create_id(manager)
    manager.registry[asset.id] = asset
    return asset
}

add_asset_by_type :: proc(manager: ^Manager, $T: typeid) -> ^T {
    asset := add_asset(manager)
    asset.data = T{}
    return &asset.data.(T)
}

get_asset :: proc(manager: ^Manager, id: ID) -> ^Asset {
    if asset, ok := manager.registry[id]; ok {
        return asset
    }
    return nil
}

get_asset_by_type :: proc(manager: ^Manager, id: ID, $T: typeid) -> ^T {
    asset := get_asset(manager, id)
    return &asset.data.(T)
}

add_asset_pack :: proc(manager: ^Manager, pack: ^Asset_Pack, path: string, files: ..string, force_process: bool = false) {
    pack.path = path
    process := force_process
    if os.exists(path) {
        file_info, error := os.stat(path, context.temp_allocator)
        
        for import_file in files {
            if !os.exists(import_file) {
                log.error("Failed to add file ", import_file, " to asset ", path, ": File doesn't exist.", sep = "")
                continue
            }
            import_file_info, error := os.stat(path, context.temp_allocator)
            
            if time.diff(file_info.modification_time, import_file_info.modification_time) > 0 {
                process = true
            }
        }
    }
    else {
        process = true
    }

    if process {
        ids := make([dynamic]ID, context.temp_allocator)

        for import_file in files {
            _, ext := os.split_filename(import_file)
            switch ext {
                case "glb":
                    import_glb_asset(manager, import_file, &ids)
                case "jpeg", "png":
                    texture := add_asset_by_type(manager, Texture)
                    pixels := stbi.load(cstring(raw_data(import_file)), &texture.width, &texture.height, &texture.channels, 0)
                    texture.pixels = make([]byte, texture.width * texture.height * texture.channels)
                    copy(texture.pixels, pixels[:len(texture.pixels)])
                    stbi.image_free(pixels)
                    append(&ids, texture.id)
                case "svg":
                    graphic := add_asset_by_type(manager, Graphic)
                case "ttf":
                    font := add_asset_by_type()
                case "wav":
                    log.error("Asset_Pack file loading with extension", ext, "hasn't been implemented yet")
                case:
                    log.fatal("Invalid format '.", ext, "' for asset file.", sep = "")
            }
        }

        pack.assets = make([]ID, len(ids))
        write(manager, pack)
    }
    else {
        load(manager, pack, path)
    }
}

write :: proc(manager: ^Manager, pack: ^Asset_Pack) {
    total_size := size_of(File_Header)
    asset_count := u32(0)

    for id in pack.assets {
        asset := get_asset(manager, id)
        if asset == nil {
            log.error("Failed to find asset with ID ", id, " when writing asset pack ", pack.path, ".", sep="")
            continue
        }
        total_size += get_serialized_size(asset^)
        asset_count += 1
    }

    if asset_count > 0 {
        memory, error := make([]byte, total_size, context.allocator)
        if error != nil do log.fatal("Failed to allocate arena for asset processing")
        defer delete(memory)
    
        block := memory
        dump_to_memory(block, File_Header{
            magic_number = 0xffaaaacc,
            asset_count = asset_count,
        })
        block = block[size_of(File_Header):]
    
        for id in pack.assets {
            asset := get_asset(manager, id)
            if asset == nil {
                log.error("Failed to find asset with ID ", id, " when writing asset ", pack.path, ".", sep="")
                continue
            }
            size := serialize(block, asset^)
            block = block[size:]
        }
    
        write_error := os.write_entire_file(pack.path, memory)
        if write_error != nil do log.fatal("Failed to write asset file", pack.path)
        else                  do log.info("Asset_Pack", pack.path, "was successfully written")
    }
    else {
        log.error("Skipping writing for empty asset pack ", pack.path, ".", sep="")
    }
}

load :: proc(manager: ^Manager, pack: ^Asset_Pack, path: string) {
    data, error := os.read_entire_file(path, context.allocator)
    defer delete(data)
    if error != nil {
        log.error("Failed to read asset file", path)
        return
    }

    header, ok := read_file_header(data)
    if !ok {
        log.error("Asset pack file at ", path, " is corrupt. Skipping load.")
        return
    }
    block := data[size_of(File_Header):]

    assets := make([]ID, header.asset_count)
    for &id in pack.assets {
        asset := add_asset(manager)
        size := deserialize(block, asset^)
        block = block[size:]
    }

    log.info("Loaded asset pack", path)
}

release :: proc(manager: ^Manager, pack: ^Asset_Pack) {
    for id in pack.assets {
        asset := get_asset(manager, id)
        switch &variant in asset.data {
            case Material:
                delete(variant.name)
            case Mesh:
                release_mesh(&variant)
            case Texture:
                delete(variant.pixels)
            case Skeleton:
                for joint in variant.joints {
                    delete(joint.name)
                }
                delete(variant.joints)
            case Animation:
                for channel in variant.channels {
                    delete(channel.input)
                    delete(channel.output)
                }
                delete(variant.channels)
            case Graphic:
                log.fatal("Not implemented")
        }
    }
}

get_font :: proc(manager: ^Manager, name: string) -> ^Font {
    if name not_in manager.fonts {
        log.fatal("Failed to find '", name, "' font. Available fonts: ", slice.map_keys(manager.fonts), sep="")
        return &manager.fonts["DejaVuSansMono"]
    }
    return &manager.fonts[name]
}

initialize_manager :: proc(manager: ^Manager) {
    manager.language = .English

    error_pool := pool.init(&manager.pool, "link")
    if error_pool != nil {
        log.fatal("Failed to initialize asset memory pool.")
    }
    manager.next_id = 1
    
    add_font(manager, "DejaVuSansMono")
    add_font(manager, "DejaVuSans")
    add_font(manager, "BlackChancery")

    add_asset_pack(manager, &manager.catalog.system, "file/asset/system/system.ass", 
        "file/asset/system/grid.glb",
        "file/asset/system/empty.png",
        "file/asset/system/arrow.svg",
        force_process = true
    )
}
