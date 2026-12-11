package ass

import "base:runtime"
import "core:log"
import "core:slice"
import "core:strings"
import "core:reflect"
import "core:mem"
import "base:intrinsics"


dump_to_memory :: proc(memory: []byte, data: $T) {
    dst := (^T)(raw_data(memory))
    dst^ = data
}

dump_any_to_memory :: proc(memory: []byte, value: any) {
    type_info := runtime.type_info_base(type_info_of(value.id))
    mem.copy(raw_data(memory), value.data, type_info.size)
}

extract_from_memory :: proc(memory: []byte, $T: typeid) -> T {
    result, ok := slice.to_type(memory, T)
    if !ok do log.fatal("Failed to extract type '", typeid_of(T), "' from memory", sep = "")
    return result
}

extract_any_from_memory :: proc(memory: []byte, value: any) {
    type_info := type_info_of(value.id)
    write := slice.bytes_from_ptr(value.data, type_info.size)
    copy(write[:type_info.size], memory[:type_info.size])
}

get_serialized_size_string :: proc(s: string) -> int {
    return size_of(u32) + len(s)
}

serialize_string :: proc(memory: []byte, s: string) -> (size: int) {
    size = get_serialized_size_string(s)
    dump_to_memory(memory, u32(len(s)))
    bytes_copied := copy(memory[4:], s)
    assert(bytes_copied + 4 == size)
    return
}

deserialize_string :: proc(read: []byte, arena: ^mem.Arena) -> (result: string, size: int) {
    length := int(extract_from_memory(read, u32))
    block := read[size_of(u32):]
    size += size_of(u32)
    bytes, err := mem.arena_alloc_bytes(arena, length, 1)
    if err != nil {
        log.fatal("Failed to allocate string.")
    }
    copy(bytes, string(block[:length]))
    result = string(bytes)
    size += int(length)
    return
}

get_serialized_size_slice :: proc(s: $T/[]$E) -> (size: int) {
    size += size_of(u32)
    size += slice.size(s)
    return
}

serialize_slice :: proc(memory: []byte, s: $T/[]$E) -> (size: int) {
    size = get_serialized_size_slice(s)
    length := u32(len(s))
    dump_to_memory(memory, length)
    if length > 0 {
        copied := copy(memory[4:size], slice.to_bytes(s))
        assert(copied + 4 == size)
    }
    return
}

deserialize_slice :: proc(memory: []byte, $T: typeid/[]$E, allocator: mem.Allocator) -> (result: []E, size: int) {
    length := extract_from_memory(memory, u32)
    size += size_of(u32)
    block := memory[size_of(u32):]
    result = make([]E, length, allocator)
    raw := cast([^]E)raw_data(block)
    copy(result, raw[:length])
    size += int(length) * size_of(E)
    return
}

make_raw_slice :: proc(count: int, type_info: ^runtime.Type_Info, arena: ^mem.Arena) -> (s: runtime.Raw_Slice) {
	bytes, err := mem.arena_alloc_bytes(arena, count * type_info.size, type_info.align)
	if err != nil {
        log.fatal("Failed to allocate raw slice.")
    }
	s = runtime.Raw_Slice{raw_data(bytes), count}
	return
}

widen_to_u32 :: proc(out: []u32, src: [^]$T, count: int) {
    for i in 0..<count {
        out[i] = u32(src[i])
    }
}

get_serialized_size_matrix :: proc(mat: $M/matrix[$R, $C]f32) -> int {
    return R * C * size_of(f32)
}

serialize_matrix :: proc(memory: []byte, mat: $M/matrix[$R, $C]f32) -> (size: int) {
    block := memory

    for i in 0..<R {
        for j in 0..<C {
            dump_to_memory(block, mat[i, j])
            size += size_of(f32)
            block = block[size_of(f32):]
        }
    }

    return
}

deserialize_matrix :: proc(memory: []byte, mat: ^$M/matrix[$R, $C]f32) -> (size: int) {
    block := memory

    for i in 0..<R {
        for j in 0..<C {
            mat[i, j] = extract_from_memory(block, f32)
            size += size_of(f32)
            block = block[size_of(f32):]
        }
    }

    return
}

get_serialized_size :: proc(value: any) -> (size: int) {
    type_info := runtime.type_info_underlying(type_info_of(value.id))
    value := any{value.data, type_info.id}
    #partial switch info in type_info.variant {
        case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float,
             ^runtime.Type_Info_Complex, ^runtime.Type_Info_Quaternion:
            size = type_info.size
        case ^runtime.Type_Info_Matrix:
            size = info.column_count * info.elem_stride * info.elem_size
        case ^runtime.Type_Info_String:
            str := value.(string)
            size = get_serialized_size_string(str)
        case ^runtime.Type_Info_Slice:
            size = size_of(u32)
            elem_type := runtime.type_info_underlying(info.elem)
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float,
                     ^runtime.Type_Info_Complex, ^runtime.Type_Info_Quaternion, ^runtime.Type_Info_Array:
                    size += reflect.length(value) * info.elem_size
                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice, ^runtime.Type_Info_String, ^runtime.Type_Info_Union:
                    it: int
                    for elem, index in reflect.iterate_array(value, &it) {
                        size += get_serialized_size(elem)
                    }
                case:
                    log.fatal("Not implemented.")
            }
        case ^runtime.Type_Info_Array:
            elem_type := runtime.type_info_underlying(info.elem)
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float,
                     ^runtime.Type_Info_Complex, ^runtime.Type_Info_Quaternion:
                    size += reflect.length(value) * info.elem_size
                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice, ^runtime.Type_Info_String:
                    it: int
                    for elem, index in reflect.iterate_array(value, &it) {
                        size += get_serialized_size(elem)
                    }
                case:
                    log.fatal("Not implemented.")
            }
        case ^runtime.Type_Info_Struct:
            for field in reflect.struct_fields_zipped(type_info.id) {
                field_name := field.name
                if tag, ok := reflect.struct_tag_lookup(field.tag, "serialize"); ok {
                    if (tag == "false") {
                        continue
                    }
                }
                field_value := reflect.struct_field_value(value, field)
                size += get_serialized_size(field_value)
            }
        case ^runtime.Type_Info_Union:
            tag := any{rawptr(uintptr(value.data) + info.tag_offset), info.tag_type.id}
            size = get_serialized_size(tag)
            variant_value := reflect.get_union_variant(value)
            size += get_serialized_size(variant_value)
        case ^runtime.Type_Info_Pointer, ^runtime.Type_Info_Multi_Pointer, ^runtime.Type_Info_Procedure:
            size = 0
        case:
            log.fatal("Not implemented.")
    }
    return
}

serialize :: proc(memory: []byte, value: any) -> (size: int) {
    type_info := runtime.type_info_underlying(type_info_of(value.id))
    value := any{value.data, type_info.id}
    #partial switch info in type_info.variant {
        case ^runtime.Type_Info_Struct:
            block := memory
            for field in reflect.struct_fields_zipped(type_info.id) {
                field_name := field.name
                if tag, ok := reflect.struct_tag_lookup(field.tag, "serialize"); ok {
                    if (tag == "false") {
                        continue
                    }
                }
                field_value := reflect.struct_field_value(value, field)
                field_size := serialize(block, field_value)
                size += field_size
                block = block[field_size:]
            }
        case ^runtime.Type_Info_Boolean:
            bool_value := value.(bool)
            dump_to_memory(memory, bool_value)
            size += size_of(bool)
        case ^runtime.Type_Info_Integer:
            if info.signed {
                switch type_info.size {
                    case 1:
                        i8_value := value.(i8)
                        dump_to_memory(memory, i8_value)
                        size += 1
                    case 2:
                        i16_value := value.(i16)
                        dump_to_memory(memory, i16_value)
                        size += 2
                    case 4:
                        i32_value := value.(i32)
                        dump_to_memory(memory, i32_value)
                        size += 4
                    case 8:
                        i64_value, ok := reflect.as_i64(value)
                        assert(ok)
                        dump_to_memory(memory, i64_value)
                        size += 8
                    case 16:
                        i128_value := value.(i128)
                        dump_to_memory(memory, i128_value)
                        size += 16
                    case:
                        log.fatal("Not implemented.")
                }
            }
            else {
                switch type_info.size {
                    case 1:
                        u8_value := value.(u8)
                        dump_to_memory(memory, u8_value)
                        size += 1
                    case 2:
                        u16_value := value.(u16)
                        dump_to_memory(memory, u16_value)
                        size += 2
                    case 4:
                        u32_value := value.(u32)
                        dump_to_memory(memory, u32_value)
                        size += 4
                    case 8:
                        u64_value, ok := reflect.as_u64(value.(u64))
                        assert(ok)
                        dump_to_memory(memory, u64_value)
                        size += 8
                    case 16:
                        u128_value := value.(u128)
                        dump_to_memory(memory, u128_value)
                        size += 16
                    case:
                        log.fatal("Not implemented.")
                }
            }
        case ^runtime.Type_Info_Float:
            switch type_info.size {
                case 2:
                    f16_value := value.(f16)
                    dump_to_memory(memory, f16_value)
                    size += 2
                case 4:
                    f32_value := value.(f32)
                    dump_to_memory(memory, f32_value)
                    size += 4
                case 8:
                    f64_value := value.(f64)
                    dump_to_memory(memory, f64_value)
                    size += 8
                case:
                    log.fatal("Not implemented")
            }
        case ^runtime.Type_Info_Complex:
            switch type_info.size {
                case 4:
                    c32_value := value.(complex32)
                    dump_to_memory(memory, c32_value)
                    size += 4
                case 8:
                    c64_value := value.(complex64)
                    dump_to_memory(memory, c64_value)
                    size += 8
                case 16:
                    c128_value := value.(complex128)
                    dump_to_memory(memory, c128_value)
                    size += 16
                case:
                    log.fatal("Not implemented.")
            }
        case ^runtime.Type_Info_Quaternion:
            switch type_info.size {
                case 8:
                    quaternion64_value := value.(quaternion64)
                    dump_to_memory(memory, quaternion64_value)
                    size += 8
                case 16:
                    quaternion128_value := value.(quaternion128)
                    dump_to_memory(memory, quaternion128_value)
                    size += 16
                case 32:
                    quaternion256_value := value.(quaternion256)
                    dump_to_memory(memory, quaternion256_value)
                    size += 32
                case:
                    log.fatal("Not implemented")
            }
        case ^runtime.Type_Info_Matrix:
            size = info.column_count * info.elem_stride * info.elem_size
            read := slice.bytes_from_ptr(value.data, size)
            copy(memory, read)
        case ^runtime.Type_Info_String:
            str := value.(string)
            size += serialize_string(memory, str)
        case ^runtime.Type_Info_Slice:
            raw_slice := cast(^runtime.Raw_Slice)value.data
            length := u32(raw_slice.len)
            dump_to_memory(memory, length)
            size += size_of(u32)
            block := memory[size_of(u32):]
            elem_type := runtime.type_info_underlying(info.elem)
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float,
                     ^runtime.Type_Info_Complex, ^runtime.Type_Info_Quaternion, ^runtime.Type_Info_Array:
                    size += raw_slice.len * info.elem_size
                    copy(block, slice.bytes_from_ptr(raw_slice.data, raw_slice.len * info.elem_size))
                
                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice, ^runtime.Type_Info_String, ^runtime.Type_Info_Union:
                    it: int
                    for element, index in reflect.iterate_array(value, &it) {
                        element_size := serialize(block, element)
                        size += element_size
                        block = block[element_size:]
                    }
                case:
                    log.error("Slice of invalid element type ", elem_type.id, ".", sep="")
            }
        case ^runtime.Type_Info_Array:
            block := memory
            elem_type := runtime.type_info_underlying(info.elem)
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float,
                     ^runtime.Type_Info_Complex, ^runtime.Type_Info_Quaternion:
                    size += info.count * info.elem_size
                    copy(block, slice.bytes_from_ptr(value.data, info.count * info.elem_size))
                
                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice:
                    it: int
                    for element, index in reflect.iterate_array(value, &it) {
                        element_size := serialize(block, element)
                        size += element_size
                        block = block[element_size:]
                    }
                case:
                    log.error("Array of invalid element type ", elem_type.id, ".", sep="")
            }
        case ^runtime.Type_Info_Union:
            tag := any{rawptr(uintptr(value.data) + info.tag_offset), info.tag_type.id}
            size = serialize(memory, tag)
            block := memory[size:]
            variant_value := reflect.get_union_variant(value)
            size += serialize(block, variant_value)
        case ^runtime.Type_Info_Pointer, ^runtime.Type_Info_Multi_Pointer, ^runtime.Type_Info_Procedure:
            size = 0
        case:
            log.fatal("Not implemented.")
    }
    return
}

// Due to alignment, serialization depends on the state of the block of memory, so we pass the total as a pointer.
add_necessary_memory_size :: proc(total: ^int, value: any) {
    type_info := runtime.type_info_underlying(type_info_of(value.id))
    #partial switch info in type_info.variant {
        case ^runtime.Type_Info_Pointer, ^runtime.Type_Info_Multi_Pointer, ^runtime.Type_Info_Soa_Pointer,
             ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float, ^runtime.Type_Info_Complex,
             ^runtime.Type_Info_Quaternion, ^runtime.Type_Info_Matrix, ^runtime.Type_Info_Array:
            return
        case ^runtime.Type_Info_String:
            total^ += len(value.(string))
        case ^runtime.Type_Info_Slice:
            raw_slice := cast(^runtime.Raw_Slice)value.data
            elem_type := runtime.type_info_underlying(info.elem)
            total^ = mem.align_forward_int(total^, elem_type.align)
            total^ += raw_slice.len * info.elem_size
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice:
                    it: int
                    for element, index in reflect.iterate_array(value, &it) {
                        add_necessary_memory_size(total, element)
                    }
            }
        case ^runtime.Type_Info_Struct:
            for field in reflect.struct_fields_zipped(type_info.id) {
                field_name := field.name
                if tag, ok := reflect.struct_tag_lookup(field.tag, "serialize"); ok {
                    if (tag == "false") {
                        continue
                    }
                }
                field_value := reflect.struct_field_value(value, field)
                add_necessary_memory_size(total, field_value)
            }
        case ^runtime.Type_Info_Union:
            variant_value := reflect.get_union_variant(value)
            add_necessary_memory_size(total, variant_value)
    }
}

deserialize :: proc(memory: []byte, value: any, arena: ^mem.Arena) -> (size: int) {
    type_info := runtime.type_info_underlying(type_info_of(value.id))
    value := any{value.data, type_info.id}
    #partial switch info in type_info.variant {
        case ^runtime.Type_Info_Pointer, ^runtime.Type_Info_Multi_Pointer, ^runtime.Type_Info_Soa_Pointer:
            size = 0
        case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float, ^runtime.Type_Info_Complex,
             ^runtime.Type_Info_Quaternion:
            dst_value := value
            extract_any_from_memory(memory, value)
            size = type_info.size
        case ^runtime.Type_Info_Matrix:
            size = info.column_count * info.elem_stride * info.elem_size
            write := slice.bytes_from_ptr(value.data, size)
            copy(write, memory)
        case ^runtime.Type_Info_String:
            ptr := cast(^string)value.data
            ptr^, size = deserialize_string(memory, arena)
        case ^runtime.Type_Info_Slice:
            length := int(extract_from_memory(memory, u32))
            size += size_of(u32)
            block := memory[size_of(u32):]
            raw_slice := cast(^runtime.Raw_Slice)value.data
            elem_type := runtime.type_info_underlying(info.elem)
            raw_slice^ = make_raw_slice(length, elem_type, arena)
            it: int
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float, ^runtime.Type_Info_Complex,
                     ^runtime.Type_Info_Quaternion, ^runtime.Type_Info_Array:
                    elements_size := info.elem_size * length
                    copy(slice.bytes_from_ptr(raw_slice.data, elements_size), block)
                    size += elements_size

                case ^runtime.Type_Info_Struct, ^runtime.Type_Info_Slice, ^runtime.Type_Info_String, ^runtime.Type_Info_Union:
                    for element, index in reflect.iterate_array(value, &it) {
                        element_size := deserialize(block, element, arena)
                        size += element_size
                        block = block[element_size:]
                    }
                
                case:
                    log.fatal("Not implemented.")
            }
        case ^runtime.Type_Info_Array:
            it: int
            elem_type := runtime.type_info_underlying(info.elem)
            block := memory
            #partial switch elem_info in elem_type.variant {
                case ^runtime.Type_Info_Boolean, ^runtime.Type_Info_Integer, ^runtime.Type_Info_Float, ^runtime.Type_Info_Complex,
                     ^runtime.Type_Info_Quaternion:
                    size = info.size
                    copy(slice.bytes_from_ptr(value.data, size), block)
                
                case ^runtime.Type_Info_Struct:
                    for element, index in reflect.iterate_array(value, &it) {
                        element_size := deserialize(block, element, arena)
                        size += element_size
                        block = block[element_size:]
                    }
                
                case:
                    log.fatal("Not implemented.")
            }
        case ^runtime.Type_Info_Struct:
            block := memory
            for field in reflect.struct_fields_zipped(type_info.id) {
                field_name := field.name
                if tag, ok := reflect.struct_tag_lookup(field.tag, "serialize"); ok {
                    if (tag == "false") {
                        continue
                    }
                }
                field_value := reflect.struct_field_value(value, field)
                if field_value.data == nil {
                    log.fatal("Struct field value for field '", field_name, "' failed.", sep="")
                }
                field_size := deserialize(block, field_value, arena)
                size += field_size
                block = block[field_size:]
            }
        case ^runtime.Type_Info_Union:
            tag := any{rawptr(uintptr(value.data) + info.tag_offset), info.tag_type.id}
            tag_size := deserialize(memory, tag, arena)
            block := memory[tag_size:]
            size += tag_size
            variant_value := reflect.get_union_variant(value)
            size += deserialize(block, variant_value, arena)
        case:
            log.fatal("Not implemented")
    }
    return
}
