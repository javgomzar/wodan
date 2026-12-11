package ass

import "core:log"
import "core:slice"
import "core:container/pool"


Topology :: enum u32 {
    Point,
    Line,
    Line_Strip,
    Triangle,
    Triangle_Strip,
}

Material :: struct {
    base_color:     [4]f32,
    emissive:       [3]f32,
    metallic:       f32,
    roughness:      f32,
    specular:       f32,
    texture: struct {
        color:    ID,
        normal:   ID,
        pbr:      ID,
        emissive: ID,
        specular: ID,
    },
}

Primitive :: struct {
    topology:         Topology,
    indices:          []u32,
    positions:        []Vertex_Position,
    attributes:       []Vertex_Attributes,
    joints:           []Vertex_Joint,
    material:         ID,
    position_offset:  int `serialize:"false"`,
    attribute_offset: int `serialize:"false"`,
    joint_offset:     int `serialize:"false"`,
    index_offset:     int `serialize:"false"`,
}

Mesh :: struct {
    primitives: []Primitive,
}

release_mesh :: proc(mesh: ^Mesh) {
    for primitive in mesh.primitives {
        if len(primitive.positions) > 0  do delete(primitive.positions)
        if len(primitive.indices) > 0    do delete(primitive.indices)
        if len(primitive.attributes) > 0 do delete(primitive.attributes)
        if len(primitive.joints) > 0     do delete(primitive.joints)
    }
    delete(mesh.primitives)
}
