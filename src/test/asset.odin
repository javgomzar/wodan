package test

import "core:mem"
import "core:slice"
import "core:reflect"
import "core:testing"
import "../ass"


@(test)
test_serialization_string :: proc(t: ^testing.T) {
    test_string: string = "This is a test string."

    expected_size := ass.get_serialized_size_string(test_string)
    block := make([]byte, expected_size, context.temp_allocator)

    bytes_written := ass.serialize_string(block, test_string)
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, test_string)
    testing.expect(t, bytes_needed == len(test_string))
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    result_string, size := ass.deserialize_string(block, &arena)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, test_string == result_string)
    testing.expect(t, size == expected_size)
}

@(test)
test_serialization_slice :: proc(t: ^testing.T) {
    numbers: []int = { 1, 2, 3 }
    expected_size := ass.get_serialized_size_slice(numbers)
    block := make([]byte, expected_size, context.temp_allocator)

    bytes_written := ass.serialize_slice(block, numbers)
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, numbers)
    testing.expect(t, bytes_needed == len(numbers) * size_of(int))
    deserialized_block := make([]byte, bytes_needed)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    allocator := mem.arena_allocator(&arena)
    result, actual_size := ass.deserialize_slice(block, []int, allocator)
    testing.expect(t, expected_size == actual_size)

    testing.expect(t, reflect.equal(result, numbers, including_indirect_array_recursion = true))
}

@(test)
test_serialization_matrix :: proc(t: ^testing.T) {
    mat: matrix[4,6]f32 = {
        1, 2, 3, 4, 5, 6,
       -1,-2,-3,-4,-5,-6,
        0,-0, 9, 9, 9, 1E-20,
        9, 9, 9, 9, 9, 1E20,
    }

    expected_size := ass.get_serialized_size_matrix(mat)
    memory := make([]byte, expected_size)
    defer delete(memory)
    
    bytes_written := ass.serialize_matrix(memory, mat)
    testing.expect(t, expected_size == bytes_written)
    
    loaded_mat: matrix[4,6]f32
    loaded_size := ass.deserialize_matrix(memory, &loaded_mat)
    testing.expect(t, loaded_size == expected_size)
    testing.expect(t, mat == loaded_mat)
}

@(test)
test_serialization_struct :: proc(t: ^testing.T) {
    Test_Enum :: enum {
        First_Value,
        Second_Value,
        Third_Value
    }

    Test_Struct :: struct {
        test_bool: bool,
        test_int: i32,
        test_uint: u64,
        test_float: f32,
        test_string: string,
        test_complex: complex32,
        test_quaternion: quaternion128,
        test_slice: []i32,
        test_array: [3]f32,
        test_enum: Test_Enum,
        test_ptr: rawptr,
    }

    test_struct := Test_Struct{
        test_bool = true,
        test_int = 42069,
        test_uint = 42,
        test_float = 3.14,
        test_string = "This is a test string.",
        test_complex = complex(7, 7),
        test_quaternion = quaternion(w=0.5, x=0.5, y=0.5, z=0.5),
        test_slice = {1, 2, 3, 4},
        test_array = {0.618, 1.618, 1E10},
        test_enum = Test_Enum.Second_Value,
        test_ptr = rawptr(uintptr(1)),
    }

    expected_size := ass.get_serialized_size(test_struct)
    memory := make([]byte, expected_size)
    defer delete(memory)

    bytes_written := ass.serialize(memory, test_struct)
    testing.expect(t, expected_size == bytes_written)
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, test_struct)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)

    load_struct: Test_Struct
    load_size := ass.deserialize(memory, load_struct, &arena)
    testing.expect(t, bytes_written == load_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, test_struct.test_bool == load_struct.test_bool)
    testing.expect(t, test_struct.test_int == load_struct.test_int)
    testing.expect(t, test_struct.test_uint == load_struct.test_uint)
    testing.expect(t, test_struct.test_float == load_struct.test_float)
    testing.expect(t, test_struct.test_string == load_struct.test_string)
    testing.expect(t, test_struct.test_complex == load_struct.test_complex)
    testing.expect(t, test_struct.test_quaternion == load_struct.test_quaternion)
    testing.expect(t, slice.equal(test_struct.test_slice, load_struct.test_slice))
    testing.expect(t, test_struct.test_array == test_struct.test_array)
    testing.expect(t, test_struct.test_enum == load_struct.test_enum)
    testing.expect(t, load_struct.test_ptr == nil)
}

@(test)
test_serialization_union :: proc(t: ^testing.T) {
    Test_Union_Type :: union{int, struct {x: f32, y: f32}, string}

    test_union: Test_Union_Type = "Hello"
    expected_size := ass.get_serialized_size(test_union)
    memory := make([]byte, expected_size)
    defer delete(memory)

    bytes_written := ass.serialize(memory, test_union)
    testing.expect(t, expected_size == bytes_written)
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, test_union)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    load_union: Test_Union_Type
    load_size := ass.deserialize(memory, load_union, &arena)
    testing.expect(t, bytes_written == load_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, load_union.(string) == test_union.(string))
}

@(test)
test_serialization_material :: proc(t: ^testing.T) {
    material: ass.Material = {
        base_color = {0.5, 0.5, 0.5, 1.0},
        roughness = 1.0,
        metallic = 1.0,
    }

    expected_size := ass.get_serialized_size(material)
    memory := make([]byte, expected_size)
    defer delete(memory)

    texture_id_to_index := make(map[ass.ID]u32)
    defer delete(texture_id_to_index)
    texture_id_to_index[0] = 0

    write_size := ass.serialize(memory, material)
    testing.expect(t, expected_size == write_size)

    deserialized_material: ass.Material
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, material)
    deserialized_block := make([]byte, bytes_needed)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    read_size := ass.deserialize(memory, deserialized_material, &arena)
    testing.expect(t, write_size == read_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, material.base_color == deserialized_material.base_color)
    testing.expect(t, material.metallic == deserialized_material.metallic)
    testing.expect(t, material.roughness == deserialized_material.roughness)
    testing.expect(t, material.emissive == deserialized_material.emissive)
    testing.expect(t, material.specular == deserialized_material.specular)
}

@(test)
test_serialization_mesh :: proc(t: ^testing.T) {
    mesh: ass.Mesh

    positions := [3]ass.Vertex_Position{
        {0, 0, 0},
        {0, 1, 0},
        {0, 0, 1},
    }

    attributes := [3]ass.Vertex_Attributes{
        {
            color = {1, 0, 0, 1},
            normal = {1, 0, 0},
            texture = {0, 0},
        },
        {
            color = {0, 1, 0, 1},
            normal = {0, 1, 0},
            texture = {0, 1},
        },
        {
            color = {0, 0, 1, 1},
            normal = {0, 0, 1},
            texture = {1, 0},
        },
    }

    joints := [3]ass.Vertex_Joint{
        {
            joints = {0, 1, 2, 3},
            weights = {1, 0, 0, 0},
        },
        {
            joints = {0, 1, 2, 3},
            weights = {0, 1, 0, 0},
        },
        {
            joints = {0, 1, 2, 3},
            weights = {0, 0, 1, 0},
        },
    }

    indices := [3]u32{0, 1, 2}

    primitives := [2]ass.Primitive{
        {
            topology = .Triangle,
            positions = positions[:],
            attributes = attributes[:],
            joints = joints[:],
            indices = indices[:],
        },
        {
            topology = .Triangle_Strip,
            positions = positions[:],
            attributes = attributes[:],
            joints = joints[:],
            indices = indices[:],
        },
    }

    mesh.primitives = primitives[:]

    expected_size := ass.get_serialized_size(mesh)
    block := make([]byte, expected_size)
    defer delete(block)

    write_size := ass.serialize(block, mesh)
    testing.expect(t, expected_size == write_size)

    deserialized_mesh: ass.Mesh
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, mesh)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    read_size := ass.deserialize(block, deserialized_mesh, &arena)
    testing.expect(t, write_size == read_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, len(mesh.primitives) == len(deserialized_mesh.primitives))
    for primitive, index in mesh.primitives {
        deserialized_primitive := deserialized_mesh.primitives[index]
        testing.expect(t, primitive.topology == deserialized_primitive.topology)
        testing.expect(t, slice.equal(primitive.positions, deserialized_primitive.positions))
        testing.expect(t, slice.equal(primitive.indices, deserialized_primitive.indices))
        testing.expect(t, slice.equal(primitive.attributes, deserialized_primitive.attributes))
        testing.expect(t, slice.equal(primitive.joints, deserialized_primitive.joints))
    }
}

@(test)
test_serialization_skeleton :: proc(t: ^testing.T) {
    skeleton := ass.Skeleton{
        root_joint = 0,
        joints = {
            {
                id = 0,
                name = "Joint 0",
                parent = -1,
                inverse_bind = 1,
                rest_pose = 1,
                local_pose = {
                    translation = 0,
                    rotation = 1,
                    scale = 1,
                },
            },
            {
                id = 1,
                name = "Joint 1",
                parent = 0,
                inverse_bind = 1,
                rest_pose = 1,
                local_pose = {
                    translation = {0, 1, 0},
                    rotation = 1,
                    scale = 1,
                },
            },
        },
    }
    
    expected_size := ass.get_serialized_size(skeleton)
    memory := make([]byte, expected_size)
    defer delete(memory)
    bytes_written := ass.serialize(memory, skeleton)
    testing.expect(t, expected_size == bytes_written)

    loaded_skeleton: ass.Skeleton
    bytes_needed := 0
    ass.add_necessary_memory_size(&bytes_needed, skeleton)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    ass.deserialize(memory, loaded_skeleton, &arena)
    testing.expect(t, skeleton.root_joint == loaded_skeleton.root_joint)
    testing.expect(t, len(skeleton.joints) == len(loaded_skeleton.joints))

    for joint, index in skeleton.joints {
        loaded_joint := loaded_skeleton.joints[index]
        testing.expect(t, joint.id == loaded_joint.id)
        testing.expect(t, joint.name == loaded_joint.name)
        testing.expect(t, joint.parent == loaded_joint.parent)
        testing.expect(t, joint.inverse_bind == loaded_joint.inverse_bind)
        testing.expect(t, joint.rest_pose == loaded_joint.rest_pose)
        testing.expect(t, joint.local_pose == loaded_joint.local_pose)
    }
}

@(test)
test_serialization_animation :: proc(t: ^testing.T) {
    animation: ass.Animation = {
        skeleton = ass.ass_id("skeleton_1"),
        channels = {
            {
                joint = 0,
                target = .Translation,
                interpolation = .CubicSpline,
                min_time = 0,
                max_time = 1,
                input = {0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1},
                output = {
                    0, 0, 0,
                    0.1, 0.1, 0.1,
                    0.2, 0.2, 0.2,
                    0.3, 0.3, 0.3,
                    0.4, 0.4, 0.4,
                    0.5, 0.5, 0.5,
                    0.6, 0.6, 0.6,
                    0.7, 0.7, 0.7,
                    0.8, 0.8, 0.8,
                    0.9, 0.9, 0.9,
                    1.0, 1.0, 1.0,
                },
            },
            {
                joint = 1,
                target = .Rotation,
                interpolation = .Linear,
                min_time = 0,
                max_time = 1,
                input = {0, 0.5, 1},
                output = {
                    0, 0, 0, 1,
                    1, 0, 0, 0,
                    0, 1, 0, 0,
                }
            }
        },
    }

    expected_size := ass.get_serialized_size(animation)
    memory := make([]byte, expected_size)
    defer delete(memory)
    bytes_written := ass.serialize(memory, animation)
    testing.expect(t, expected_size == bytes_written)

    loaded_animation: ass.Animation
    bytes_needed: int = 0
    ass.add_necessary_memory_size(&bytes_needed, animation)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    loaded_size := ass.deserialize(memory, loaded_animation, &arena)
    testing.expect(t, expected_size == loaded_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, animation.skeleton == loaded_animation.skeleton)
    for channel, index in animation.channels {
        loaded_channel := loaded_animation.channels[index]
        testing.expect(t, channel.joint == loaded_channel.joint)
        testing.expect(t, channel.target == loaded_channel.target)
        testing.expect(t, channel.interpolation == loaded_channel.interpolation)
        testing.expect(t, channel.min_time == loaded_channel.min_time)
        testing.expect(t, channel.max_time == loaded_channel.max_time)
        testing.expect(t, slice.equal(channel.input, loaded_channel.input))
        testing.expect(t, slice.equal(channel.output, loaded_channel.output))
    }
}

@(test)
test_serialize_font :: proc(t: ^testing.T) {
    font := ass.import_ttf("file/asset/test/BlackChancery.ttf", .English, context.temp_allocator)
    expected_size := ass.get_serialized_size(font)
    memory := make([]byte, expected_size)
    defer delete(memory)
    bytes_written := ass.serialize(memory, font)
    testing.expect(t, bytes_written == expected_size)

    loaded_font: ass.Font
    bytes_needed: int = 0
    ass.add_necessary_memory_size(&bytes_needed, font)
    deserialized_block := make_aligned([]byte, bytes_needed, 64)
    defer delete(deserialized_block)
    arena: mem.Arena
    mem.arena_init(&arena, deserialized_block)
    loaded_size := ass.deserialize(memory, loaded_font, &arena)
    testing.expect(t, loaded_size == expected_size)
    testing.expect(t, arena.offset == bytes_needed)

    testing.expect(t, font.space_advance == loaded_font.space_advance)
    testing.expect(t, font.line_jump == loaded_font.line_jump)
    testing.expect(t, font.min_x == loaded_font.min_x)
    testing.expect(t, font.max_x == loaded_font.max_x)
    testing.expect(t, font.min_y == loaded_font.min_y)
    testing.expect(t, font.max_y == loaded_font.max_y)
    testing.expect(t, font.units_per_em == loaded_font.units_per_em)
    testing.expect(t, len(font.glyphs) == len(loaded_font.glyphs))
    for glyph, glyph_idx in font.glyphs {
        loaded_glyph := loaded_font.glyphs[glyph_idx]
        testing.expect(t, glyph.id == loaded_glyph.id)
        testing.expect(t, glyph.code == loaded_glyph.code)
        testing.expect(t, glyph.min_x == loaded_glyph.min_x)
        testing.expect(t, glyph.max_x == loaded_glyph.max_x)
        testing.expect(t, glyph.min_y == loaded_glyph.min_y)
        testing.expect(t, glyph.max_y == loaded_glyph.max_y)
        testing.expect(t, glyph.advance == loaded_glyph.advance)
        testing.expect(t, glyph.left_side_bearing == loaded_glyph.left_side_bearing)
        testing.expect(t, glyph.composite == loaded_glyph.composite)
        testing.expect(t, glyph.n_positions == loaded_glyph.n_positions)
        testing.expect(t, glyph.n_triangle_fan_indices == loaded_glyph.n_triangle_fan_indices)
        testing.expect(t, glyph.n_interior_bezier_indices == loaded_glyph.n_interior_bezier_indices)
        testing.expect(t, glyph.n_exterior_bezier_indices == loaded_glyph.n_exterior_bezier_indices)
        for contour, cont_idx in glyph.contours {
            loaded_contour := loaded_glyph.contours[cont_idx]
            for point, point_idx in contour.points {
                testing.expect(t, point == loaded_contour.points[point_idx])
            }
        }
    }

    delete(font.code_to_index)
    delete(font.glyph_id_to_index)
}

@(test)
test_load_graphic :: proc(t: ^testing.T) {
    graphic := ass.load_graphic("file/asset/system/arrow.svg")
}
